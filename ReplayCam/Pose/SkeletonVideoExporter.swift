import AVFoundation
import CoreGraphics

/// Writes a copy of a clip with the detected skeleton drawn on every frame.
/// Reading and writing the video only; the drawing is `SkeletonRenderer`.
nonisolated enum SkeletonVideoExporter {

    static func export(url: URL, analyses: [FrameAnalysis],
                       progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.noVideoTrack
        }
        let naturalSize = try await track.load(.naturalSize)
        let preferredTransform = try await track.load(.preferredTransform)
        let videoSize = naturalSize.applying(preferredTransform)
        let outputSize = CGSize(width: abs(videoSize.width), height: abs(videoSize.height))

        // Reader
        nonisolated(unsafe) let reader = try AVAssetReader(asset: asset)
        nonisolated(unsafe) let readerOutput = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        readerOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOutput) else { throw ExportError.readerSetupFailed }
        reader.add(readerOutput)

        // Writer
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("skeleton_\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: outURL)
        nonisolated(unsafe) let writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(outputSize.width),
            AVVideoHeightKey: Int(outputSize.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000]
        ]
        nonisolated(unsafe) let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false

        nonisolated(unsafe) let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(outputSize.width),
                kCVPixelBufferHeightKey as String: Int(outputSize.height)
            ]
        )
        guard writer.canAdd(writerInput) else { throw ExportError.writerSetupFailed }
        writer.add(writerInput)

        guard reader.startReading() else { throw reader.error ?? ExportError.readerSetupFailed }
        guard writer.startWriting() else { throw writer.error ?? ExportError.writerSetupFailed }
        writer.startSession(atSourceTime: .zero)

        let totalSeconds = duration.seconds
        // Must be a serial queue: concurrent callbacks appending at once crash the writer.
        let writeQueue = DispatchQueue(label: "com.replaycam.skeleton.write", qos: .userInitiated)

        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                // Resumes exactly once — including when the writer stops part-way
                // (app sent to the background, disk full), which used to hang forever.
                let finish = ResumeOnce(cont)

                writerInput.requestMediaDataWhenReady(on: writeQueue) {
                    while writerInput.isReadyForMoreMediaData {
                        guard !finish.isDone else { return }
                        guard reader.status == .reading,
                              let sampleBuffer = readerOutput.copyNextSampleBuffer() else {
                            if reader.status == .failed {
                                finish.fail(reader.error ?? ExportError.readFailed)
                            } else {
                                writerInput.markAsFinished()
                                finish.succeed()
                            }
                            return
                        }

                        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                        let t = pts.seconds
                        if totalSeconds > 0 { progress(t / totalSeconds) }

                        // Find nearest analysis frame
                        let analysis = analyses.nearest(to: t)

                        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { continue }

                        // Composite skeleton onto frame
                        let appended: Bool
                        if let analysis, let pose = analysis.poses.first,
                           let composited = SkeletonRenderer.render(pose, onto: imageBuffer,
                                                                    outputSize: outputSize) {
                            appended = adaptor.append(composited, withPresentationTime: pts)
                        } else {
                            appended = adaptor.append(imageBuffer, withPresentationTime: pts)
                        }
                        if !appended {
                            finish.fail(writer.error ?? ExportError.writeFailed)
                            return
                        }
                    }
                    // Not ready for more. If the writer died, this block is never called again.
                    if writer.status != .writing {
                        finish.fail(writer.error ?? ExportError.writeFailed)
                    }
                }

                AssetWriterWatchdog.watch(writer, finish)
            }

            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                writer.finishWriting { cont.resume() }
            }
            guard writer.status == .completed else {
                throw writer.error ?? ExportError.writeFailed
            }
            return outURL
        } catch {
            reader.cancelReading()
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: outURL)
            throw error
        }
    }

    enum ExportError: LocalizedError {
        case noVideoTrack, readerSetupFailed, writerSetupFailed, readFailed, writeFailed
        var errorDescription: String? {
            switch self {
            case .readFailed:         return "影片讀取失敗"
            case .noVideoTrack:       return "找不到影片軌道"
            case .readerSetupFailed:  return "無法建立影片讀取器"
            case .writerSetupFailed:  return "無法建立影片寫入器"
            case .writeFailed:        return "影片寫入失敗"
            }
        }
    }
}
