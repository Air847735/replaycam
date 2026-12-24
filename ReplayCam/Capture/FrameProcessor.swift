import AVFoundation
import os
import UIKit

/// The work done for every camera frame: stamp it, store it in the rolling buffer,
/// and produce the live and the delayed picture.
///
/// It knows nothing about the capture session or the screen. Frames come in through
/// `process(_:)`; pictures go out through the two callbacks, on the main thread.
nonisolated final class FrameProcessor: @unchecked Sendable {
    /// The rolling buffer this processor fills. Safe to read from any thread.
    let buffer = FrameBuffer()
    /// The queue the camera delivers frames on.
    let queue = DispatchQueue(label: "com.replaycam.frames", qos: .userInteractive)

    /// Called on the main thread with a new picture, or nil to take the picture off
    /// the screen. Set both once, before the first frame.
    var onLivePicture: @MainActor (UIImage?) -> Void = { _ in }
    var onDelayedPicture: @MainActor (UIImage?) -> Void = { _ in }
    /// Called on the main thread with a small picture for the film strip and the time
    /// it was captured.
    var onStripPicture: @MainActor (UIImage, TimeInterval) -> Void = { _, _ in }
    /// Called on the main thread when everything buffered so far was thrown away.
    var onBufferCleared: @MainActor () -> Void = {}

    private static let log = Logger(subsystem: "com.tiss.ReplayCam", category: "camera")
    private static let jpegQualityKey = CIImageRepresentationOption(
        rawValue: kCGImageDestinationLossyCompressionQuality as String
    )
    private static let jpegQuality = 0.45
    /// Long side of the live picture, in pixels.
    private static let livePictureSize: CGFloat = 600
    /// Long side of the delayed picture, in pixels.
    private static let delayedPictureSize: CGFloat = 1920
    /// Height of a picture on the film strip, in pixels.
    private static let stripPictureHeight: CGFloat = 200

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let decodeQueue = DispatchQueue(label: "com.replaycam.decode", qos: .userInitiated)

    // ── Shared between the camera thread and everyone else ──────────────────
    private struct SharedState {
        var delaySeconds: Double = 3.0
        var lastArrival: TimeInterval = 0
        var intrinsics: Data?
        var captureFPS: Int32 = 30
        var showsDelayedPicture = true
    }
    private let shared = OSAllocatedUnfairLock(initialState: SharedState())

    // ── Touched only on the camera thread ───────────────────────────────────
    private var clock = FrameClock()
    private var frameCount = 0
    /// Whether the delayed picture is currently on screen.
    private var delayedShown = false
    private var droppedSinceReport = 0
    private var lastDropReport: TimeInterval = 0
    /// When the last film strip picture was captured (0 = none since the last reset).
    private var lastStripPicture: TimeInterval = 0

    /// True while a delayed picture is being decoded. If decoding ever falls behind,
    /// the next frame is skipped instead of queueing up (which would add extra,
    /// growing delay on top of the one the user chose).
    private let decodeBusy = OSAllocatedUnfairLock(initialState: false)

    // MARK: - Settings and status (any thread)

    /// How far behind "now" the delayed picture runs.
    var delaySeconds: Double {
        get { shared.withLock { $0.delaySeconds } }
        set { shared.withLock { $0.delaySeconds = newValue } }
    }

    /// Whether the delayed picture is being produced. Switched off while a replay is on
    /// screen, which then has the decoder to itself. Recording is not affected.
    var showsDelayedPicture: Bool {
        get { shared.withLock { $0.showsDelayedPicture } }
        set { shared.withLock { $0.showsDelayedPicture = newValue } }
    }

    /// When the most recent frame arrived (0 = none since the last reset).
    var lastArrival: TimeInterval { shared.withLock { $0.lastArrival } }

    /// Camera intrinsics from the most recent frame that carried them.
    var intrinsics: Data? { shared.withLock { $0.intrinsics } }

    /// Frame rate the camera is really running at.
    var captureFPS: Int32 { shared.withLock { $0.captureFPS } }

    /// Tells the processor the frame rate the camera will deliver, and sizes the
    /// buffer to match.
    func configure(fps: Int) {
        shared.withLock { $0.captureFPS = Int32(fps) }
        buffer.configure(maxDuration: CaptureFormatPicker.bufferSeconds(for: fps), fps: fps)
    }

    /// Frees memory by keeping only the most recent part of the buffer.
    func trim(toLast seconds: TimeInterval) {
        buffer.trimToLastSeconds(seconds)
        ciContext.clearCaches()
    }

    /// Forgets every buffered frame and takes both pictures off the screen.
    /// Waits for a frame that is still being processed, so do not call it from `queue`.
    func reset() {
        queue.sync {
            buffer.clear()
            clock.reset()
            frameCount = 0
            lastStripPicture = 0
            shared.withLock { $0.lastArrival = 0; $0.intrinsics = nil }
            clearPictures()
        }
    }

    // MARK: - Frames (camera thread)

    /// Handles one camera frame.
    func process(_ sampleBuffer: CMSampleBuffer) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // Camera intrinsics (available when enabled on the connection)
        let intrinsics = CMGetAttachment(
            sampleBuffer,
            key: kCMSampleBufferAttachmentKey_CameraIntrinsicMatrix,
            attachmentModeOut: nil
        ) as? Data

        // `now` drives the delay lookup; the stamp is when the frame was really captured.
        let now = CaptureClock.now
        let stamp = clock.stamp(pts: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds, now: now)
        if stamp.followsGap {
            // The camera stopped for a while (interruption, background, …). Start
            // collecting afresh rather than showing or saving footage with a hole in it.
            buffer.clear()
            clearPictures()
            lastStripPicture = 0
        }

        let (delaySeconds, captureFPS, showsDelayed) = shared.withLock { state -> (Double, Int, Bool) in
            state.lastArrival = now
            if let intrinsics { state.intrinsics = intrinsics }
            return (state.delaySeconds, Int(state.captureFPS), state.showsDelayedPicture)
        }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let jpeg = ciContext.jpegRepresentation(
            of: ciImage, colorSpace: CGColorSpaceCreateDeviceRGB(),
            options: [Self.jpegQualityKey: Self.jpegQuality]
        ) else { return }
        buffer.append(TimestampedFrame(jpegData: jpeg, timestamp: stamp.time))

        frameCount += 1
        if frameCount % FrameTiming.cacheFlushInterval == 0 { ciContext.clearCaches() }

        if frameCount % FrameTiming.displayStride(captureFPS: captureFPS, displayFPS: FrameTiming.liveDisplayFPS) == 0 {
            showLivePicture(of: ciImage)
        }
        if showsDelayed,
           frameCount % FrameTiming.displayStride(captureFPS: captureFPS, displayFPS: FrameTiming.delayedDisplayFPS) == 0 {
            showDelayedPicture(from: now - delaySeconds)
        }
        if stamp.time - lastStripPicture >= FrameTiming.stripInterval(bufferSeconds: buffer.maxDuration) {
            lastStripPicture = stamp.time
            addStripPicture(of: ciImage, capturedAt: stamp.time)
        }
    }

    /// Counts frames the system discarded before we saw them — usually because the
    /// previous one was still being processed (phone too hot or too busy) — and
    /// reports them in the log at most every 5 seconds.
    func noteDroppedFrame(reason: String?) {
        droppedSinceReport += 1
        let now = CaptureClock.now
        guard now - lastDropReport >= 5 else { return }
        Self.log.warning("camera dropped \(self.droppedSinceReport) frame(s) since last report, reason: \(reason ?? "unknown"), thermal state: \(ProcessInfo.processInfo.thermalState.rawValue)")
        droppedSinceReport = 0
        lastDropReport = now
    }

    // MARK: - Pictures

    /// Scales the frame down and hands it to the live window.
    private func showLivePicture(of frame: CIImage) {
        autoreleasepool {
            let extent = frame.extent
            let scale = Self.livePictureSize / max(extent.width, extent.height)
            let small = frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let cg = ciContext.createCGImage(small, from: small.extent) else { return }
            let picture = UIImage(cgImage: cg)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.onLivePicture(picture) }
            }
        }
    }

    /// Makes a small picture of the frame for the film strip.
    private func addStripPicture(of frame: CIImage, capturedAt time: TimeInterval) {
        autoreleasepool {
            let scale = Self.stripPictureHeight / frame.extent.height
            let small = frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let cg = ciContext.createCGImage(small, from: small.extent) else { return }
            let picture = UIImage(cgImage: cg)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.onStripPicture(picture, time) }
            }
        }
    }

    /// Looks up the frame captured at `time` and hands it to the delayed picture.
    private func showDelayedPicture(from time: TimeInterval) {
        guard let frame = buffer.findFrame(nearTimestamp: time) else {
            // The buffer has no frame that old (not collected yet, trimmed, or the
            // delay was raised). Show the countdown instead of a frozen picture.
            if delayedShown { clearDelayedPicture() }
            return
        }
        delayedShown = true
        let alreadyDecoding = decodeBusy.withLock { busy -> Bool in
            defer { busy = true }
            return busy
        }
        guard !alreadyDecoding else { return }

        decodeQueue.async { [weak self] in
            guard let self else { return }
            defer { self.decodeBusy.withLock { $0 = false } }
            autoreleasepool {
                guard let picture = UIImage(data: frame.jpegData)?
                    .decodedForDisplay(maxDimension: Self.delayedPictureSize) else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self.onDelayedPicture(picture) }
                }
            }
        }
    }

    /// Removes the delayed picture. Goes through `decodeQueue` so it lands after
    /// any picture that is still being decoded.
    private func clearDelayedPicture() {
        delayedShown = false
        decodeQueue.async { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.onDelayedPicture(nil) }
            }
        }
    }

    private func clearPictures() {
        clearDelayedPicture()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.onLivePicture(nil)
                self?.onBufferCleared()
            }
        }
    }
}
