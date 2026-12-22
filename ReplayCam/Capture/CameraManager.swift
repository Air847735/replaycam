import AVFoundation
import Combine
import os
import UIKit

/// The capture screen's model: what it shows and what it can ask the camera to do.
///
/// The work itself is done by three helpers — `CaptureSessionController` (the
/// camera session), `FrameProcessor` (every frame: buffer and pictures) and
/// `CaptureEventMonitor` (system notifications). This class connects them and
/// keeps the published state.
@MainActor
final class CameraManager: ObservableObject {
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

    private static let log = Logger(subsystem: "com.tiss.ReplayCam", category: "camera")
    /// How much history survives a memory warning.
    private static let memoryWarningKeepSeconds: TimeInterval = 15

    /// The per-frame work: buffering the frames and producing the two pictures.
    private let frames: FrameProcessor
    /// The camera session.
    private let session: CaptureSessionController
    /// System notifications while the camera is on.
    private let events = CaptureEventMonitor()
    private var bufferTimer: AnyCancellable?

    init() {
        let frames = FrameProcessor()
        self.frames = frames
        session = CaptureSessionController(frames: frames)
        frames.onLivePicture = { [weak self] picture in self?.realtimeImage = picture }
        frames.onDelayedPicture = { [weak self] picture in self?.delayedImage = picture }
    }

    // MARK: - Public API

    func checkPermissions() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            setupCamera()
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if granted { setupCamera() } else { errorMessage = CaptureMessages.permissionRefused }
            }
        default:
            if let problem = CaptureMessages.permissionProblem(for: status) { errorMessage = problem }
        }
    }

    func setDelay(_ seconds: Double) {
        frames.delaySeconds = seconds
        if seconds > frames.buffer.duration { delayedImage = nil }
    }

    func saveRecentFrames(duration: TimeInterval) {
        guard !isSaving else { return }
        let recent = frames.buffer.frames(since: CaptureClock.now - duration)
        guard !recent.isEmpty else { return }

        isSaving = true
        ClipSaver.save(frames: recent, fps: frames.captureFPS, intrinsics: frames.intrinsics) { [weak self] failure in
            self?.isSaving = false
            self?.saveError = failure
            self?.showSuccess = (failure == nil)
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
        events.stop()
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        isRunning = false
        isStalled = false
        interruptionMessage = nil
        bufferFrameCount = 0
        bufferDuration = 0
        session.stop()
    }

    /// Publishes buffer status twice a second and notices when frames stop arriving.
    func startMonitoring() {
        bufferTimer = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.refreshStatus() }
    }

    /// Frees memory by keeping only the most recent part of the buffer.
    func trimBuffer(toLast seconds: TimeInterval) {
        frames.trim(toLast: seconds)
    }

    /// Handles one camera frame: stores it in the rolling buffer and refreshes the
    /// live and delayed pictures. The real camera delivers its frames straight to
    /// the frame processor; this is the same entry point for tests, which have no camera.
    nonisolated func process(_ sampleBuffer: CMSampleBuffer) {
        frames.process(sampleBuffer)
    }

    /// Counts a frame the system discarded. For tests, like `process(_:)`.
    nonisolated func noteDroppedFrame(reason: String?) {
        frames.noteDroppedFrame(reason: reason)
    }

    /// Reacts to something the system did while the camera is on.
    func handle(_ event: CaptureEvent) {
        switch event {
        case .orientationChanged(let orientation):
            guard orientation.isValidInterfaceOrientation else { return }
            session.setOrientation(CaptureSessionController.videoOrientation(for: orientation))

        case .memoryWarning:
            Self.log.warning("memory warning: trimming buffer")
            trimBuffer(toLast: Self.memoryWarningKeepSeconds)

        case .interrupted(let reasonCode):
            let reason = reasonCode.flatMap(AVCaptureSession.InterruptionReason.init(rawValue:))
            Self.log.warning("capture interrupted, reason \(reasonCode ?? -1)")
            interruptionMessage = CaptureMessages.interruption(for: reason)

        case .interruptionEnded:
            interruptionMessage = nil

        case .thermalStateChanged(let state):
            Self.log.warning("thermal state changed to \(state.rawValue) (0 nominal … 3 critical)")

        case .runtimeError(let description):
            // The capture pipeline failed (e.g. media services were reset): start it again.
            Self.log.error("capture runtime error: \(description)")
            session.restartIfStopped()
        }
    }

    // MARK: - Status

    private func refreshStatus() {
        bufferFrameCount = frames.buffer.count
        bufferDuration   = frames.buffer.duration

        let stalled = FrameTiming.isStalled(lastArrival: frames.lastArrival, now: CaptureClock.now)
        if stalled {
            // Never leave a frozen picture on screen looking like live video.
            if delayedImage != nil { delayedImage = nil }
            if realtimeImage != nil { realtimeImage = nil }
        }
        if stalled != isStalled { isStalled = stalled }
    }

    // MARK: - Starting the camera

    private func setupCamera() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        let requested = Int(targetFPS)

        session.start(
            position: cameraPosition,
            requestedFPS: requested,
            orientation: CaptureSessionController.videoOrientation(for: UIDevice.current.orientation)
        ) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let problem):
                self.errorMessage = problem.message
            case .success(let started):
                self.errorMessage = ""
                self.isRunning = true
                self.activeFPS = started.fps
                self.fpsNotice = CaptureMessages.fpsNotice(requested: requested, actual: started.fps)
                self.events.start(for: started.session) { [weak self] event in self?.handle(event) }
                self.startMonitoring()
            }
        }
    }
}
