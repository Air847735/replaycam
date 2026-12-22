import AVFoundation
import os
import Photos
import UIKit

/// What happened when a clip was captured, stored inside the clip itself so a
/// problem video can be diagnosed from the file alone.
///
/// `held` is the number of output frames that repeat the previous picture because
/// the camera did not deliver a frame in time. 0 means a perfectly smooth capture;
/// a large number means the phone could not keep up (heat, load, …).
/// `capture` is the resolution the camera really delivered.
struct ExportStats: Equatable {
    let fps: Int
    let sourceFrames: Int
    let outputFrames: Int
    let held: Int
    let captureSize: CGSize
    let exportSize: CGSize

    init(fps: Int, sourceFrames: Int, slots: [Int], captureSize: CGSize, exportSize: CGSize) {
        self.fps = fps
        self.sourceFrames = sourceFrames
        self.outputFrames = slots.count
        self.held = slots.count - Set(slots).count
        self.captureSize = captureSize
        self.exportSize = exportSize
    }

    var summary: String {
        "v1 fps=\(fps) source=\(sourceFrames) output=\(outputFrames) held=\(held)"
        + " capture=\(Int(captureSize.width))x\(Int(captureSize.height))"
        + " size=\(Int(exportSize.width))x\(Int(exportSize.height))"
    }
}

/// The text ReplayCam stores in a clip's "description" field.
///
/// MP4 files only keep a few standard metadata fields — custom keys are silently
/// dropped when the file is written — so everything goes into the description as
/// `ReplayCam key=value key=value …`.
enum ClipMetadata {
    static let marker = "ReplayCam"

    static func description(stats: ExportStats, intrinsics: Data?) -> String {
        var text = "\(marker) \(stats.summary)"
        if let intrinsics { text += " intrinsics=\(intrinsics.base64EncodedString())" }
        return text
    }

    /// The raw description of a clip, or nil if it was not written by this version.
    static func read(from url: URL) async -> String? {
        let asset = AVURLAsset(url: url)
        guard let formats = try? await asset.load(.availableMetadataFormats) else { return nil }
        for format in formats {
            for item in (try? await asset.loadMetadata(for: format)) ?? [] {
                if let text = try? await item.load(.stringValue), text.hasPrefix(marker) { return text }
            }
        }
        return nil
    }

    /// Splits a description into its `key=value` fields.
    static func fields(of description: String) -> [String: String] {
        var result: [String: String] = [:]
        for token in description.split(separator: " ") {
            guard let eq = token.firstIndex(of: "=") else { continue }
            result[String(token[..<eq])] = String(token[token.index(after: eq)...])
        }
        return result
    }
}

enum VideoExporter {
    private static let log = Logger(subsystem: "com.tiss.ReplayCam", category: "export")

    private static let portraitSize  = CGSize(width: 1080, height: 1920)
    private static let landscapeSize = CGSize(width: 1920, height: 1080)

    /// Legacy key. MP4 never actually stored it (custom keys are dropped), so no
    /// existing clip contains it; kept only because VideoAnalyzer still looks for it.
    static let intrinsicsMetadataKey = "com.replaycam.cameraIntrinsics"

    static func export(frames: [TimestampedFrame], fps: Int32 = 30,
                       intrinsics: Data? = nil) async throws -> URL {
        guard let first = frames.first else { throw ExportError.noFrames }
        let firstSize = UIImage(data: first.jpegData)?.size ?? CGSize(width: 1080, height: 1920)
        let exportSize = firstSize.width > firstSize.height ? landscapeSize : portraitSize

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("replay_\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: url)

        nonisolated(unsafe) let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)

        nonisolated(unsafe) let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(exportSize.width),
            AVVideoHeightKey: Int(exportSize.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 5_000_000]
        ])
        videoInput.expectsMediaDataInRealTime = false

        nonisolated(unsafe) let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: Int(exportSize.width),
                kCVPixelBufferHeightKey as String: Int(exportSize.height),
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
        )

        // Place frames by their real capture time on a constant-fps grid. Where the
        // camera dropped frames, the previous picture is held, so the clip always
        // lasts as long as the action really did (see ExportTimeline).
        let slots = ExportTimeline.sourceIndices(timestamps: frames.map(\.timestamp), fps: Int(fps))
        let stats = ExportStats(fps: Int(fps), sourceFrames: frames.count, slots: slots,
                                captureSize: firstSize, exportSize: exportSize)
        log.info("export \(stats.summary)")

        // Capture health + camera intrinsics, in the one text field MP4 preserves.
        let info = AVMutableMetadataItem()
        info.identifier = .commonIdentifierDescription
        info.value      = ClipMetadata.description(stats: stats, intrinsics: intrinsics) as NSString
        info.extendedLanguageTag = "und"
        writer.metadata = [info]

        guard writer.canAdd(videoInput) else { throw ExportError.cannotAddInput }
        writer.add(videoInput)
        guard writer.startWriting() else { throw writer.error ?? ExportError.startFailed }
        writer.startSession(atSourceTime: .zero)

        do {
            try await writeFrames(frames, slots: slots, fps: fps, exportSize: exportSize,
                                  writer: writer, input: videoInput, adaptor: adaptor)
            writer.endSession(atSourceTime: CMTime(value: CMTimeValue(slots.count), timescale: fps))
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                writer.finishWriting { cont.resume() }
            }
            guard writer.status == .completed else {
                throw writer.error ?? ExportError.exportFailed
            }
            return url
        } catch {
            // Never leave a half-written file behind.
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// Feeds the frames to the writer: output frame `k` shows `frames[slots[k]]`.
    ///
    /// Always finishes: if the writer stops part-way (app sent to the background,
    /// disk full, …) this throws instead of waiting forever for a callback that
    /// will never come.
    static func writeFrames(_ frames: [TimestampedFrame], slots: [Int], fps: Int32, exportSize: CGSize,
                            writer: AVAssetWriter, input videoInput: AVAssetWriterInput,
                            adaptor: AVAssetWriterInputPixelBufferAdaptor) async throws {
        nonisolated(unsafe) let writer = writer
        nonisolated(unsafe) let videoInput = videoInput
        nonisolated(unsafe) let adaptor = adaptor

        // Must be a serial queue. On a concurrent one, two callbacks can run at the
        // same time and both append — AVFoundation then raises an exception (crash).
        let writeQueue = DispatchQueue(label: "com.replaycam.export.write", qos: .userInitiated)

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let finish = ResumeOnce(cont)
            var slot = 0
            var lastSource = -1
            var lastBuffer: CVPixelBuffer?

            videoInput.requestMediaDataWhenReady(on: writeQueue) {
                while videoInput.isReadyForMoreMediaData {
                    guard !finish.isDone else { return }
                    guard slot < slots.count else {
                        videoInput.markAsFinished()
                        finish.succeed()
                        return
                    }
                    let source = slots[slot]
                    let time   = CMTime(value: CMTimeValue(slot), timescale: fps)
                    slot += 1
                    var appended = true
                    autoreleasepool {
                        // Only decode when the picture changes; a held frame re-uses the buffer.
                        if source != lastSource {
                            lastSource = source
                            if let pb = UIImage(data: frames[source].jpegData)?.toPixelBuffer(fitting: exportSize) {
                                lastBuffer = pb
                            }
                        }
                        if let pb = lastBuffer {
                            appended = adaptor.append(pb, withPresentationTime: time)
                        }
                    }
                    if !appended {
                        finish.fail(writer.error ?? ExportError.exportFailed)
                        return
                    }
                }
                // Not ready for more. If that is because the writer died, this block
                // will not be called again — report it now.
                if writer.status != .writing {
                    finish.fail(writer.error ?? ExportError.exportFailed)
                }
            }

            watch(writer, finish)
        }
    }

    /// Safety net for a writer failure that happens between callbacks: without it
    /// the export would wait forever for a callback that never comes.
    static func watch(_ writer: AVAssetWriter, _ finish: ResumeOnce) {
        nonisolated(unsafe) let writer = writer
        Task.detached(priority: .utility) {
            while !finish.isDone {
                try? await Task.sleep(for: .milliseconds(250))
                if writer.status == .failed || writer.status == .cancelled {
                    finish.fail(writer.error ?? ExportError.exportFailed)
                }
            }
        }
    }

    /// Resumes a continuation exactly once, from whichever thread gets there first.
    final class ResumeOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, Error>?

        init(_ continuation: CheckedContinuation<Void, Error>) { self.continuation = continuation }

        var isDone: Bool { lock.withLock { continuation == nil } }

        func succeed() { take()?.resume() }
        func fail(_ error: Error) { take()?.resume(throwing: error) }

        private func take() -> CheckedContinuation<Void, Error>? {
            lock.withLock {
                defer { continuation = nil }
                return continuation
            }
        }
    }

    static func moveToClipsDirectory(from tempURL: URL) throws -> URL {
        let dir = ClipStore.clipsDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(tempURL.lastPathComponent)
        try FileManager.default.moveItem(at: tempURL, to: dest)
        return dest
    }

    static func saveToPhotoLibrary(url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw ExportError.noPhotoLibraryPermission
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }

    enum ExportError: LocalizedError {
        case noFrames, cannotAddInput, startFailed, exportFailed, noPhotoLibraryPermission
        var errorDescription: String? {
            switch self {
            case .noFrames:                return "沒有可儲存的畫面"
            case .cannotAddInput:          return "無法建立影片輸入"
            case .startFailed:             return "無法開始寫入"
            case .exportFailed:            return "影片匯出失敗"
            case .noPhotoLibraryPermission: return "需要相簿權限才能儲存"
            }
        }
    }
}
