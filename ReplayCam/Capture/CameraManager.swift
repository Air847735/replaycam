import AVFoundation
import Combine
import os
import UIKit

@MainActor
final class CameraManager: NSObject, ObservableObject {
    @Published var realtimeImage: UIImage?
    @Published var delayedImage: UIImage?
    @Published var isRunning = false
    @Published var isSaving = false
    @Published var bufferFrameCount = 0
    @Published var bufferDuration: TimeInterval = 0
    @Published var errorMessage = ""
    @Published var showSuccess = false
    /// Non-nil when the last save failed; shown to the user as an alert.
    @Published var saveError: String?
    /// True while the camera should be running but no frames are arriving
    /// (phone call, another app using the camera, overheating, …).
    @Published var isStalled = false
    /// Why the camera is paused, when iOS tells us.
    @Published var interruptionMessage: String?

    @Published var currentPosition: AVCaptureDevice.Position = .back
    /// Frame rate actually in use; drives the delay / save-length limits in the UI.
    @Published var activeFPS: Int = 30
    /// Set when the requested frame rate was not available on this camera.
    @Published var fpsNotice: String?

    /// Frame rate the user asked for (Settings).
    nonisolated(unsafe) var targetFPS: Int32 = 30
    nonisolated(unsafe) var cameraPosition: AVCaptureDevice.Position = .back

    nonisolated private static let log = Logger(subsystem: "com.tiss.ReplayCam", category: "camera")
    nonisolated private static let jpegQualityKey = CIImageRepresentationOption(
        rawValue: kCGImageDestinationLossyCompressionQuality as String
    )
    /// A pause between frames longer than this counts as an interruption.
    nonisolated private static let gapLimit: TimeInterval = 1.0
    /// How much history survives a memory warning.
    private static let memoryWarningKeepSeconds: TimeInterval = 15

    private let frameBuffer = FrameBuffer()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Screen refresh targets. Updates are tied to camera frames ("every Nth frame")
    /// rather than to a timer, so they stay perfectly even: a time threshold that
    /// doesn't divide the camera's frame interval silently skips frames.
    nonisolated private static let delayedDisplayFPS  = 30
    nonisolated private static let realtimeDisplayFPS = 15
    private let decodeQueue  = DispatchQueue(label: "com.replaycam.decode",  qos: .userInitiated)
    private let sessionQueue = DispatchQueue(label: "com.replaycam.session", qos: .userInitiated)
    private let frameQueue   = DispatchQueue(label: "com.replaycam.frames",  qos: .userInteractive)

    // ── State shared between the camera thread and the main thread ──────────
    private struct SharedState {
        var delaySeconds: Double = 3.0
        /// When the most recent frame arrived (0 = none since the camera started).
        var lastArrival: TimeInterval = 0
        var intrinsics: Data?
        /// Frame rate the camera is really running at.
        var captureFPS: Int32 = 30
    }
    private let shared = OSAllocatedUnfairLock(initialState: SharedState())

    // ── Touched only on the camera thread (`frameQueue`) ────────────────────
    nonisolated(unsafe) private var lastFrameTimestamp: TimeInterval = 0
    nonisolated(unsafe) private var frameCount = 0
    /// Whether the delayed picture is currently on screen.
    nonisolated(unsafe) private var delayedShown = false
    nonisolated(unsafe) private var droppedSinceReport = 0
    nonisolated(unsafe) private var lastDropReport: TimeInterval = 0

    /// True while a delayed picture is being decoded. If decoding ever falls behind,
    /// the next frame is skipped instead of queueing up (which would add extra,
    /// growing delay on top of the one the user chose).
    private let decodeBusy = OSAllocatedUnfairLock(initialState: false)

    // ── Touched only on `sessionQueue` ──────────────────────────────────────
    nonisolated(unsafe) private var captureSession: AVCaptureSession?
    nonisolated(unsafe) private var videoConnection: AVCaptureConnection?

    private var bufferTimer: AnyCancellable?
    private var observers: [NSObjectProtocol] = []

    // MARK: - Public API

    func checkPermissions() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:    setupCamera()
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if granted { setupCamera() } else { errorMessage = "需要相機權限才能使用" }
            }
        case .denied:        errorMessage = "請到設定中開啟相機權限"
        case .restricted:    errorMessage = "相機權限受限"
        @unknown default:    break
        }
    }

    func setDelay(_ seconds: Double) {
        shared.withLock { $0.delaySeconds = seconds }
        if seconds > frameBuffer.duration { delayedImage = nil }
    }

    func saveRecentFrames(duration: TimeInterval) {
        guard !isSaving else { return }
        let now = CaptureClock.now
        let frames = frameBuffer.frames(since: now - duration)
        guard !frames.isEmpty else { return }

        isSaving = true
        let (capturedIntrinsics, fps) = shared.withLock { ($0.intrinsics, $0.captureFPS) }

        // Ask iOS for extra time so a save in progress can finish if the user
        // leaves the app or locks the screen.
        let backgroundTime = BackgroundTaskToken(name: "ReplayCam.save")

        Task.detached(priority: .userInitiated) { [weak self] in
            let failure: String?
            do {
                let tempURL = try await VideoExporter.export(
                    frames: frames,
                    fps: fps,
                    intrinsics: capturedIntrinsics
                )
                do {
                    _ = try VideoExporter.moveToClipsDirectory(from: tempURL)
                } catch {
                    try? FileManager.default.removeItem(at: tempURL)
                    throw error
                }
                failure = nil
            } catch {
                Self.log.error("save failed: \(error.localizedDescription)")
                failure = error.localizedDescription
            }
            await MainActor.run { [weak self] in
                if failure == nil { ClipStore.shared.refresh() }
                self?.isSaving = false
                self?.saveError = failure
                self?.showSuccess = (failure == nil)
                backgroundTime.end()
            }
        }
    }

    func switchCamera() {
        let newPosition: AVCaptureDevice.Position = (cameraPosition == .back) ? .front : .back
        cameraPosition = newPosition
        currentPosition = newPosition
        // Show "starting" instead of the other camera's last picture.
        isRunning = false
        delayedImage = nil
        realtimeImage = nil
        setupCamera()
    }

    func applyFPSSetting(_ fps: Int) {
        targetFPS = Int32(fps)
    }

    /// Longest delay the buffer can serve at the current frame rate.
    var maxDelay: Double {
        min(30, CaptureFormatPicker.bufferSeconds(for: activeFPS))
    }

    /// Stops the camera and releases the buffered frames. Call when leaving the camera screen.
    func stop() {
        bufferTimer = nil
        removeObservers()
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        isRunning = false
        isStalled = false
        interruptionMessage = nil
        bufferFrameCount = 0
        bufferDuration = 0
        // Strong capture: keep the manager alive until the camera is really stopped.
        sessionQueue.async { self.teardownSession() }
    }

    /// Publishes buffer status twice a second and notices when frames stop arriving.
    func startMonitoring() {
        bufferTimer = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.refreshStatus() }
    }

    /// Frees memory by keeping only the most recent part of the buffer.
    func trimBuffer(toLast seconds: TimeInterval) {
        frameBuffer.trimToLastSeconds(seconds)
        ciContext.clearCaches()
    }

    // MARK: - Status

    private func refreshStatus() {
        bufferFrameCount = frameBuffer.count
        bufferDuration   = frameBuffer.duration

        let lastArrival = shared.withLock { $0.lastArrival }
        let stalled = lastArrival > 0 && CaptureClock.now - lastArrival > Self.gapLimit
        if stalled {
            // Never leave a frozen picture on screen looking like live video.
            if delayedImage != nil { delayedImage = nil }
            if realtimeImage != nil { realtimeImage = nil }
        }
        if stalled != isStalled { isStalled = stalled }
    }

    // MARK: - Session setup / teardown

    private func setupCamera() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        let initialOrientation = Self.avOrientation(for: UIDevice.current.orientation)
        let position = cameraPosition
        let requested = Int(targetFPS)

        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.teardownSession()   // no-op the first time; stops the old camera when switching

            let session = AVCaptureSession()
            session.beginConfiguration()
            session.sessionPreset = .high

            guard
                let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
                let input  = try? AVCaptureDeviceInput(device: device),
                session.canAddInput(input)
            else {
                Task { @MainActor in self.errorMessage = "找不到相機" }
                return
            }
            session.addInput(input)

            // Pick a format that really supports the requested frame rate at ≤1080p.
            // Asking a format for a rate it cannot do raises an exception (crash),
            // so fall back to a lower rate instead and tell the user.
            let choice = CaptureFormatPicker.resolve(
                requestedFPS: requested,
                formats: device.formats.map(CaptureFormatCandidate.init(format:))
            )
            var chosenFPS = 30
            do {
                try device.lockForConfiguration()
                if let index = choice.index {
                    device.activeFormat = device.formats[index]
                    chosenFPS = choice.fps
                }
                if CaptureFormatCandidate(format: device.activeFormat).supports(fps: chosenFPS) {
                    let frameDuration = CMTime(value: 1, timescale: CMTimeScale(chosenFPS))
                    device.activeVideoMinFrameDuration = frameDuration
                    device.activeVideoMaxFrameDuration = frameDuration
                }
                device.unlockForConfiguration()
            } catch {
                Self.log.error("lockForConfiguration failed: \(error.localizedDescription)")
            }
            let fps = chosenFPS
            self.shared.withLock { $0.captureFPS = Int32(fps) }
            self.frameBuffer.configure(maxDuration: CaptureFormatPicker.bufferSeconds(for: fps), fps: fps)

            let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
            Self.log.info("camera format \(dims.width)x\(dims.height) @ \(fps)fps (requested \(requested))")

            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: self.frameQueue)

            guard session.canAddOutput(output) else {
                Task { @MainActor in self.errorMessage = "無法建立影片輸出" }
                return
            }
            session.addOutput(output)

            if let conn = output.connection(with: .video) {
                self.videoConnection = conn
                // Enable intrinsics delivery on the connection (for 3D pose accuracy)
                if conn.isCameraIntrinsicMatrixDeliverySupported {
                    conn.isCameraIntrinsicMatrixDeliveryEnabled = true
                }
                if conn.isVideoOrientationSupported {
                    conn.videoOrientation = initialOrientation
                }
            }

            session.commitConfiguration()
            self.captureSession = session
            session.startRunning()

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.errorMessage = ""
                self.isRunning = true
                self.activeFPS = fps
                self.fpsNotice = fps < requested
                    ? "此鏡頭不支援 \(requested)fps，已改用 \(fps)fps"
                    : nil
                self.installObservers(for: session)
                self.startMonitoring()
            }
        }
    }

    /// Stops the current session (if any) and forgets every buffered frame.
    /// Runs on `sessionQueue`.
    nonisolated private func teardownSession() {
        captureSession?.stopRunning()
        captureSession = nil
        videoConnection = nil
        // Wait for any frame still being processed, then reset on the camera thread.
        frameQueue.sync {
            frameBuffer.clear()
            lastFrameTimestamp = 0
            frameCount = 0
            shared.withLock { $0.lastArrival = 0; $0.intrinsics = nil }
            clearPictures()
        }
    }

    // MARK: - Notifications

    private func installObservers(for session: AVCaptureSession) {
        removeObservers()
        let center = NotificationCenter.default

        observers.append(center.addObserver(
            forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let o = UIDevice.current.orientation
                guard o.isValidInterfaceOrientation else { return }
                let orientation = Self.avOrientation(for: o)
                self.sessionQueue.async { self.videoConnection?.videoOrientation = orientation }
            }
        })

        observers.append(center.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                Self.log.warning("memory warning: trimming buffer")
                self?.trimBuffer(toLast: Self.memoryWarningKeepSeconds)
            }
        })

        observers.append(center.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
            MainActor.assumeIsolated {
                let reason = raw.flatMap(AVCaptureSession.InterruptionReason.init(rawValue:))
                Self.log.warning("capture interrupted, reason \(raw ?? -1)")
                self?.interruptionMessage = Self.message(for: reason)
            }
        })

        observers.append(center.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.interruptionMessage = nil }
        })

        observers.append(center.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { _ in
            Self.log.warning("thermal state changed to \(ProcessInfo.processInfo.thermalState.rawValue) (0 nominal … 3 critical)")
        })

        // If the capture pipeline fails (e.g. media services were reset), start it again.
        observers.append(center.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main
        ) { [weak self] note in
            let description = (note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription ?? "unknown"
            MainActor.assumeIsolated {
                Self.log.error("capture runtime error: \(description)")
                guard let self else { return }
                self.sessionQueue.async {
                    if let session = self.captureSession, !session.isRunning { session.startRunning() }
                }
            }
        })
    }

    private func removeObservers() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
    }

    private static func message(for reason: AVCaptureSession.InterruptionReason?) -> String {
        switch reason {
        case .videoDeviceNotAvailableInBackground:               return "App 在背景時相機會暫停"
        case .videoDeviceInUseByAnotherClient:                   return "相機正被其他 App 使用"
        case .videoDeviceNotAvailableWithMultipleForegroundApps: return "分割畫面時無法使用相機"
        case .videoDeviceNotAvailableDueToSystemPressure:        return "手機過熱或負載過高，相機已暫停"
        default:                                                 return "相機暫時無法使用"
        }
    }

    nonisolated private static func avOrientation(for o: UIDeviceOrientation) -> AVCaptureVideoOrientation {
        switch o {
        case .landscapeLeft:      return .landscapeRight
        case .landscapeRight:     return .landscapeLeft
        case .portraitUpsideDown: return .portraitUpsideDown
        default:                  return .portrait
        }
    }
}

// MARK: - Background time

/// Holds a UIKit background-task assertion and guarantees it is ended exactly once.
@MainActor
private final class BackgroundTaskToken {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            // Called on the main thread when the extra time runs out.
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        process(sampleBuffer)
    }

    /// The system discarded a frame before we saw it — usually because the previous
    /// one was still being processed (phone too hot or too busy).
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didDrop sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let reason = CMGetAttachment(
            sampleBuffer,
            key: kCMSampleBufferAttachmentKey_DroppedFrameReason,
            attachmentModeOut: nil
        ) as? String
        noteDroppedFrame(reason: reason)
    }

    /// Counts dropped frames and reports them in the log at most every 5 seconds.
    nonisolated func noteDroppedFrame(reason: String?) {
        droppedSinceReport += 1
        let now = CaptureClock.now
        guard now - lastDropReport >= 5 else { return }
        Self.log.warning("camera dropped \(self.droppedSinceReport) frame(s) since last report, reason: \(reason ?? "unknown"), thermal state: \(ProcessInfo.processInfo.thermalState.rawValue)")
        droppedSinceReport = 0
        lastDropReport = now
    }

    /// Handles one camera frame: stores it in the rolling buffer and refreshes the
    /// live and delayed pictures. Separate from the delegate method so tests can
    /// feed frames without a real camera.
    nonisolated func process(_ sampleBuffer: CMSampleBuffer) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // Camera intrinsics (available when enabled on the connection)
        let intrinsics = CMGetAttachment(
            sampleBuffer,
            key: kCMSampleBufferAttachmentKey_CameraIntrinsicMatrix,
            attachmentModeOut: nil
        ) as? Data

        // `now` drives UI throttling and the delay lookup; `captureTime` is when the
        // frame was really captured. Both are on the host clock. If the PTS ever looks
        // implausible (different clock), fall back to arrival time.
        let now = CaptureClock.now
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        var captureTime = (pts.isFinite && abs(now - pts) < 1.0) ? pts : now

        // The camera stopped for a while (interruption, background, …). What is in
        // the buffer no longer leads up to "now", so start collecting afresh rather
        // than showing or saving footage with a hole in it.
        if lastFrameTimestamp > 0, captureTime - lastFrameTimestamp > Self.gapLimit {
            frameBuffer.clear()
            clearPictures()
        }
        // Never let timestamps go backwards — FrameBuffer relies on ascending order.
        if captureTime <= lastFrameTimestamp { captureTime = lastFrameTimestamp + 0.0001 }
        lastFrameTimestamp = captureTime

        let (delaySeconds, captureFPS) = shared.withLock { state -> (Double, Int) in
            state.lastArrival = now
            if let intrinsics { state.intrinsics = intrinsics }
            return (state.delaySeconds, Int(state.captureFPS))
        }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let jpeg = ciContext.jpegRepresentation(
            of: ciImage, colorSpace: colorSpace,
            options: [Self.jpegQualityKey: 0.45]
        ) else { return }
        frameBuffer.append(TimestampedFrame(jpegData: jpeg, timestamp: captureTime))

        frameCount += 1
        if frameCount % 300 == 0 { ciContext.clearCaches() }

        // Live preview: every Nth frame (15/s).
        if frameCount % max(1, captureFPS / Self.realtimeDisplayFPS) == 0 {
            autoreleasepool {
                let extent = ciImage.extent
                let scale = 600.0 / max(extent.width, extent.height)
                let small = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                if let cg = ciContext.createCGImage(small, from: small.extent) {
                    nonisolated(unsafe) let thumb = UIImage(cgImage: cg)
                    DispatchQueue.main.async { [weak self] in
                        MainActor.assumeIsolated { self?.realtimeImage = thumb }
                    }
                }
            }
        }

        // Delayed picture: every Nth frame (30/s).
        if frameCount % max(1, captureFPS / Self.delayedDisplayFPS) == 0 {
            if let frame = frameBuffer.findFrame(nearTimestamp: now - delaySeconds) {
                delayedShown = true
                let alreadyDecoding = decodeBusy.withLock { busy -> Bool in
                    defer { busy = true }
                    return busy
                }
                if !alreadyDecoding {
                    decodeQueue.async { [weak self] in
                        guard let self else { return }
                        defer { self.decodeBusy.withLock { $0 = false } }
                        autoreleasepool {
                            guard let image = UIImage(data: frame.jpegData)?.decodedForDisplay(maxDimension: 1920) else { return }
                            nonisolated(unsafe) let delayed = image
                            DispatchQueue.main.async {
                                MainActor.assumeIsolated { self.delayedImage = delayed }
                            }
                        }
                    }
                }
            } else if delayedShown {
                // The buffer no longer has a frame that old (it was trimmed, or the
                // delay was raised). Show the countdown instead of a frozen picture.
                clearDelayedPicture()
            }
        }
    }

    /// Removes the delayed picture. Goes through `decodeQueue` so it lands after
    /// any picture that is still being decoded.
    nonisolated private func clearDelayedPicture() {
        delayedShown = false
        decodeQueue.async { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.delayedImage = nil }
            }
        }
    }

    nonisolated private func clearPictures() {
        clearDelayedPicture()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.realtimeImage = nil }
        }
    }
}
