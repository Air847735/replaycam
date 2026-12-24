import AVFoundation
import CoreGraphics

/// How the frames stored in a clip become the frames of the skeleton video.
///
/// A clip recorded by the app is stored the way it is shown. A phone-camera video
/// usually is not: it holds sideways frames plus a flag saying "turn a quarter
/// when playing". The skeleton video has no flag — its frames are stored upright —
/// and is never larger than `maxOutputSide`.
nonisolated struct SkeletonFrameLayout: Equatable {
    /// The longer side of the skeleton video is at most this many pixels.
    static let maxOutputSide: CGFloat = 1920

    /// Size of the skeleton video: the clip as it is shown when played, scaled down
    /// if needed. Whole, even numbers of pixels (the video encoder needs even ones).
    let outputSize: CGSize

    /// Turns a stored frame upright and scales it to `outputSize`, for a frame held
    /// as a `CIImage` (origin bottom-left). The identity when a stored frame already
    /// is what the skeleton video needs — true for every clip the app records.
    ///
    /// This is for a frame that is `naturalSize` large and shown whole. For the
    /// frames the video decoder hands out, use `frameTransform(forFrameShowing:)`.
    let frameTransform: CGAffineTransform

    /// The size of the picture a stored frame holds, as the video track reports it:
    /// in square pixels, before the rotation flag is applied.
    let naturalSize: CGSize

    /// `frameTransform` for one decoded frame, of which `visible` is the part that
    /// is shown — in the frame's own pixels, measured from its bottom-left corner
    /// (what `CVImageBufferGetCleanRect` gives).
    ///
    /// For nearly every video, and for every clip the app records, that is the
    /// whole frame at `naturalSize`, and this is `frameTransform` itself. Camcorder
    /// and broadcast formats can differ: their pixels are not square (a frame
    /// stored 720×480 is shown 853×480), or the frame has a border that is never
    /// shown. The shown part is then cut out and stretched to `naturalSize` first —
    /// what a player does, and what the analysis was given.
    func frameTransform(forFrameShowing visible: CGRect) -> CGAffineTransform {
        guard visible != CGRect(origin: .zero, size: naturalSize), visible.width > 0, visible.height > 0 else {
            return frameTransform
        }
        return CGAffineTransform(translationX: -visible.minX, y: -visible.minY)
            .concatenating(CGAffineTransform(scaleX: naturalSize.width / visible.width,
                                             y: naturalSize.height / visible.height))
            .concatenating(frameTransform)
    }

    /// `naturalSize` and `preferredTransform` as the video track reports them.
    init(naturalSize: CGSize, preferredTransform: CGAffineTransform) {
        self.naturalSize = naturalSize
        // Where the picture lands when the flag is applied (y pointing down).
        let shown = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let longest = max(shown.width, shown.height)
        let shrink = longest > Self.maxOutputSide ? Self.maxOutputSide / longest : 1
        func even(_ value: CGFloat) -> CGFloat { CGFloat(max(2, Int(value.rounded()) & ~1)) }
        let output = CGSize(width: even(shown.width * shrink), height: even(shown.height * shrink))
        outputSize = output

        guard shown.width > 0, shown.height > 0 else { frameTransform = .identity; return }
        // CIImage coordinates point up, the flag is defined pointing down: flip,
        // apply the flag, move to the origin, scale, flip back.
        let flipStored = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: naturalSize.height)
        let flipOutput = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: output.height)
        frameTransform = flipStored
            .concatenating(preferredTransform)
            .concatenating(CGAffineTransform(translationX: -shown.minX, y: -shown.minY))
            .concatenating(CGAffineTransform(scaleX: output.width / shown.width, y: output.height / shown.height))
            .concatenating(flipOutput)
    }
}

/// Writes a copy of a clip with the detected skeleton drawn on every frame.
/// Reading and writing the video only; the drawing is `SkeletonRenderer`.
nonisolated enum SkeletonVideoExporter {

    /// `stretch`: only this part of the clip, in seconds — the pictures seen between
    /// its beginning and its end, the same ones `ClipTrimmer` would take. Nil: all of it.
    @concurrent
    static func export(url: URL, analyses: [FrameAnalysis], stretch: ClosedRange<Double>? = nil,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.noVideoTrack
        }
        let naturalSize = try await track.load(.naturalSize)
        let preferredTransform = try await track.load(.preferredTransform)
        let frameRate = try await track.load(.nominalFrameRate)
        let frameSeconds = frameRate > 0 ? 1 / Double(frameRate) : 1.0 / 30
        let layout = SkeletonFrameLayout(naturalSize: naturalSize, preferredTransform: preferredTransform)
        let outputSize = layout.outputSize
        // A frame that gets no skeleton can be passed on untouched — if the stored
        // frames already are what the output needs, in shape and in colours. That
        // holds for every clip the app records. Otherwise every frame is redrawn.
        let formats = try await track.load(.formatDescriptions)
        let redrawEveryFrame = !layout.frameTransform.isIdentity || !formats.allSatisfy(hasPlainColours)

        // Reader
        nonisolated(unsafe) let reader = try AVAssetReader(asset: asset)
        nonisolated(unsafe) let readerOutput = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        readerOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOutput) else { throw ExportError.readerSetupFailed }
        reader.add(readerOutput)
        if let stretch {
            // From a little earlier, to be sure of the picture on screen at the beginning.
            reader.timeRange = CMTimeRange(start: CMTime(seconds: max(0, stretch.lowerBound - 2 * frameSeconds), preferredTimescale: 6000),
                                           end: CMTime(seconds: stretch.upperBound, preferredTimescale: 6000))
        }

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

        let wanted = stretch ?? 0...max(0, duration.seconds)
        // The time of the first picture written, which becomes the beginning of the new video.
        nonisolated(unsafe) var beginning: CMTime? = stretch == nil ? .zero : nil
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

                        let shownAt = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                        let t = shownAt.seconds
                        if stretch != nil {
                            // Over before the stretch begins, or not yet shown when it ends.
                            if t + frameSeconds < wanted.lowerBound + 0.001 { continue }
                            if t > wanted.upperBound - 0.001 { continue }
                        }
                        if beginning == nil { beginning = shownAt }
                        let pts = CMTimeSubtract(shownAt, beginning ?? .zero)
                        if wanted.upperBound > wanted.lowerBound {
                            progress(((t - wanted.lowerBound) / (wanted.upperBound - wanted.lowerBound)).clamped(to: 0...1))
                        }

                        // Find nearest analysis frame
                        let analysis = analyses.nearest(to: t)

                        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { continue }

                        // Composite skeleton onto frame
                        let pose = analysis?.poses.first
                        // What is shown of this frame is all of it — except in camcorder
                        // formats with non-square pixels or an unused border.
                        let frameTransform = layout.frameTransform(forFrameShowing: CVImageBufferGetCleanRect(imageBuffer))
                        let appended: Bool
                        if !redrawEveryFrame && frameTransform.isIdentity {
                            // The stored frame is already what the output needs: only
                            // frames with a skeleton are redrawn.
                            if let pose, let composited = SkeletonRenderer.render(pose, onto: imageBuffer,
                                                                                  outputSize: outputSize) {
                                appended = adaptor.append(composited, withPresentationTime: pts)
                            } else {
                                appended = adaptor.append(imageBuffer, withPresentationTime: pts)
                            }
                        } else if let composited = SkeletonRenderer.render(pose, onto: imageBuffer,
                                                                           outputSize: outputSize,
                                                                           frameTransform: frameTransform) {
                            // Every frame is brought to the shape it is shown in, turned
                            // upright, scaled and brought to plain colours, skeleton or not.
                            appended = adaptor.append(composited, withPresentationTime: pts)
                        } else {
                            appended = false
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

    // MARK: - Colours

    /// True when a clip is in plain video colours: labelled BT.709, or not
    /// labelled at all. Every clip the app records is.
    ///
    /// A redrawn frame comes out in plain colours whatever colours the clip is in.
    /// A frame copied untouched keeps the clip's own. For an HDR clip (what an
    /// iPhone camera records by default) or a wide-colour one, a video mixing the
    /// two would flicker between two looks, so such a clip has every frame redrawn.
    static func hasPlainColours(_ format: CMFormatDescription) -> Bool {
        func label(_ key: CFString) -> String? { CMFormatDescriptionGetExtension(format, extensionKey: key) as? String }
        return hasPlainColours(primaries: label(kCMFormatDescriptionExtension_ColorPrimaries),
                               transfer: label(kCMFormatDescriptionExtension_TransferFunction))
    }

    /// The same rule on the two labels themselves: the colour primaries and the
    /// transfer curve, as written in the video's format description.
    static func hasPlainColours(primaries: String?, transfer: String?) -> Bool {
        (primaries == nil || primaries == (kCMFormatDescriptionColorPrimaries_ITU_R_709_2 as String))
            && (transfer == nil || transfer == (kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String))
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
