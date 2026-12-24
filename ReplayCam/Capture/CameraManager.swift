import AVFoundation
import Combine
import os
import UIKit

/// One of the two camera pictures on the capture screen.
///
/// Kept apart from the rest of the screen's state because it changes up to 30 times a
/// second: only the view that draws it is updated that often. (When the whole screen
/// was, an open menu was rebuilt so often that it did not react to touches.)
@MainActor
final class CameraPicture: ObservableObject {
    @Published var image: UIImage?
}

/// The capture screen's model: what it shows and what it can ask the camera to do.
///
/// The work itself is done by three helpers — `CaptureSessionController` (the
/// camera session), `FrameProcessor` (every frame: buffer and pictures) and
/// `CaptureEventMonitor` (system notifications). This class connects them and
/// keeps the published state.
@MainActor
final class CameraManager: ObservableObject {
    /// The camera right now, and as it was a few seconds ago.
    let livePicture = CameraPicture()
    let delayedPicture = CameraPicture()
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

    /// The instant replay on screen; nil while the delayed picture is showing.
    @Published private(set) var replay: ReplayPlayer?
    /// The pictures of the film strip under the delayed picture.
    let filmstrip = LiveFilmstrip()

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
    /// When the camera began to run; nil while it does not. Frames are expected from then on.
    private var startedAt: TimeInterval?
    /// Whether the orientation sensor is on for this screen. The system counts how often
    /// it is asked for and only switches it off when it was given back as often, so
    /// starting the camera a second time must not ask again.
    private var followsOrientation = false {
        didSet {
            guard followsOrientation != oldValue else { return }
            if followsOrientation {
                UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            } else {
                UIDevice.current.endGeneratingDeviceOrientationNotifications()
            }
        }
    }

    init() {
        let frames = FrameProcessor()
        self.frames = frames
        session = CaptureSessionController(frames: frames)
        frames.onLivePicture = { [weak livePicture] picture in livePicture?.image = picture }
        frames.onDelayedPicture = { [weak delayedPicture] picture in delayedPicture?.image = picture }
        frames.onStripPicture = { [weak filmstrip, weak frames] picture, time in
            guard let frames else { return }
            filmstrip?.add(picture, at: time, window: frames.buffer.maxDuration)
        }
        frames.onBufferCleared = { [weak self] in
            self?.filmstrip.clear()
            // At once, so that the save button does not offer what is no longer there.
            self?.refreshStatus()
        }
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
        if seconds > frames.buffer.duration { delayedPicture.image = nil }
    }

    /// Saves the last `seconds` seconds shown on the delayed picture as a clip
    /// (see `CaptureScreenMath.quickSaveSpan`). While the camera is paused these are the
    /// last ones before it stopped, however long ago that was.
    func saveJustSeen(seconds: TimeInterval) {
        guard let newest = frames.buffer.newestTimestamp else { return }
        let span = CaptureScreenMath.quickSaveSpan(length: seconds, delay: frames.delaySeconds,
                                                   buffered: frames.buffer.duration)
        save(frames.buffer.frames(since: newest - span.upperBound, until: newest - span.lowerBound))
    }

    private func save(_ chosen: [TimestampedFrame]) {
        guard !isSaving, !chosen.isEmpty else { return }
        isSaving = true
        showSuccess = false
        ClipSaver.save(frames: chosen, fps: frames.captureFPS, intrinsics: frames.intrinsics) { [weak self] failure in
            self?.isSaving = false
            self?.saveError = failure
            self?.showSuccess = (failure == nil)
        }
    }

    // MARK: - Instant replay

    /// Whether enough has been collected to replay it.
    var canReplay: Bool { ReplayMath.canReplay(bufferDuration: bufferDuration) }

    /// Seconds the buffer can hold at the current frame rate: the length of the film strip.
    var bufferSeconds: Double { frames.buffer.maxDuration }

    /// Opens the instant replay on what has been collected up to now and starts playing
    /// it. The camera goes on recording behind it. Does nothing while there is too
    /// little to replay.
    func startReplay() {
        guard replay == nil,
              let player = ReplayPlayer(frames: frames.buffer.frames(since: 0), window: bufferSeconds,
                                        delay: frames.delaySeconds, strip: filmstrip.pictures) else { return }
        frames.showsDelayedPicture = false
        replay = player
        player.play()
    }

    /// Closes the replay; the delayed picture carries on.
    func endReplay() {
        guard let replay else { return }
        // The last replay picture stays for the blink of an eye until the first delayed
        // one is there — unless that will take a while; then the countdown is shown.
        let resumesAtOnce = !isStalled && frames.buffer.duration >= frames.delaySeconds
        delayedPicture.image = resumesAtOnce ? replay.picture : nil
        self.replay = nil
        frames.showsDelayedPicture = true
    }

    /// Saves the stretch chosen in the replay as a clip.
    func saveReplayRange() {
        guard let replay else { return }
        save(replay.chosenFrames)
    }

    // MARK: - Camera and settings

    func switchCamera() {
        endReplay()
        let newPosition: AVCaptureDevice.Position = (cameraPosition == .back) ? .front : .back
        cameraPosition = newPosition
        currentPosition = newPosition
        // Show "starting" instead of the other camera's last picture.
        isRunning = false
        delayedPicture.image = nil
        livePicture.image = nil
        setupCamera()
    }

    func applyFPSSetting(_ fps: Int) {
        targetFPS = Int32(fps)
    }

    /// Longest delay the buffer can serve at the current frame rate.
    var maxDelay: Double { CaptureFormatPicker.longestDelay(for: activeFPS) }

    /// Stops the camera and releases the buffered frames. Call when leaving the camera screen.
    func stop() {
        endReplay()
        bufferTimer = nil
        startedAt = nil
        events.stop()
        followsOrientation = false
        isRunning = false
        isStalled = false
        interruptionMessage = nil
        bufferFrameCount = 0
        bufferDuration = 0
        session.stop()
    }

    /// Publishes buffer status twice a second and notices when frames stop arriving, or
    /// do not even begin to.
    func startMonitoring() {
        startedAt = CaptureClock.now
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
        filmstrip.footageStart = frames.buffer.oldestTimestamp

        let lastArrival = frames.lastArrival
        // If iOS has said that the camera is paused, there is no need to wait for a first frame.
        let stalled = FrameTiming.isStalled(lastArrival: lastArrival, startedAt: startedAt, now: CaptureClock.now)
            || (startedAt != nil && lastArrival == 0 && interruptionMessage != nil)
        if stalled {
            // Never leave a frozen picture on screen looking like live video.
            if delayedPicture.image != nil { delayedPicture.image = nil }
            if livePicture.image != nil { livePicture.image = nil }
        }
        if stalled != isStalled { isStalled = stalled }
        let stoppedAt = stalled ? frames.buffer.newestTimestamp : nil
        if stoppedAt != filmstrip.stoppedAt { filmstrip.stoppedAt = stoppedAt }
    }

    // MARK: - Starting the camera

    private func setupCamera() {
        followsOrientation = true
        startedAt = nil
        interruptionMessage = nil
        let requested = Int(targetFPS)

        let newSession = AVCaptureSession()
        events.start(for: newSession) { [weak self] event in self?.handle(event) }
        session.start(
            newSession,
            position: cameraPosition,
            requestedFPS: requested,
            orientation: CaptureSessionController.videoOrientation(for: UIDevice.current.orientation)
        ) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let problem):
                self.errorMessage = problem.message
            case .success(let fps):
                self.errorMessage = ""
                self.isRunning = true
                self.activeFPS = fps
                self.fpsNotice = CaptureMessages.fpsNotice(requested: requested, actual: fps)
                self.startMonitoring()
            }
        }
    }
}
