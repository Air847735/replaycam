import CoreGraphics
import Foundation

/// What the capture screen shows in place of the delayed picture while there is none.
nonisolated enum DelayedFeedStatus: Equatable {
    /// The camera is not running yet. `error` is empty unless it could not start.
    case starting(error: String)
    /// The camera is on but no frames are arriving.
    case stalled(message: String)
    /// The buffer does not reach back as far as the chosen delay yet.
    case countdown(seconds: Int)
    /// The buffer is ready; the first picture is still being decoded.
    case loading
}

/// What a save button can do right now.
nonisolated enum SaveButtonState: Equatable {
    /// Not enough frames in the buffer yet.
    case preparing
    case ready
    /// A clip is being written.
    case saving
    /// A clip has just been written. The button says so for a moment and can already
    /// be used again.
    case saved

    /// The button's text; `action` is what it says when it is ready.
    func title(action: String) -> String {
        switch self {
        case .preparing: return "準備中"
        case .ready:     return action
        case .saving:    return "儲存中"
        case .saved:     return "已存到片段庫"
        }
    }

    var isEnabled: Bool { self == .ready || self == .saved }
}

/// The capture screen's rules and arithmetic. No camera, no UI.
nonisolated enum CaptureScreenMath {
    /// The save button stays disabled until the buffer holds this many frames.
    static let minimumFramesToSave = 10
    /// How long "已存到片段庫" stays on the save button, in seconds.
    static let savedNoticeSeconds: Double = 2.5
    /// Shortest delay that can be chosen, in seconds.
    static let minimumDelay: Double = 1
    /// Shown while the camera is paused and iOS gave no reason.
    static let defaultStallMessage = "恢復後會重新開始累積畫面"

    // MARK: - Delayed picture

    /// Whole seconds still needed before the buffer holds a frame old enough to show.
    static func waitSeconds(isRunning: Bool, delay: Double, bufferDuration: Double) -> Int {
        guard isRunning else { return 0 }
        return max(0, Int(ceil(delay - bufferDuration)))
    }

    /// What to show while there is no delayed picture.
    static func feedStatus(isRunning: Bool, isStalled: Bool,
                           delay: Double, bufferDuration: Double,
                           errorMessage: String, interruptionMessage: String?) -> DelayedFeedStatus {
        guard isRunning else { return .starting(error: errorMessage) }
        if isStalled { return .stalled(message: interruptionMessage ?? defaultStallMessage) }
        let wait = waitSeconds(isRunning: isRunning, delay: delay, bufferDuration: bufferDuration)
        return wait > 0 ? .countdown(seconds: wait) : .loading
    }

    // MARK: - Delay

    /// The delays that can be chosen, given the longest one the buffer can serve.
    static func delayRange(maxDelay: Double) -> ClosedRange<Double> {
        minimumDelay...max(minimumDelay, maxDelay)
    }

    /// The delay for a marker pulled to `time` on a strip `window` seconds long:
    /// whole seconds, within the limits.
    static func delay(atStripTime time: Double, window: Double, limits: ClosedRange<Double>) -> Double {
        (window - time).rounded().clamped(to: limits)
    }

    // MARK: - Quick save

    /// The lengths offered for the quick save: some round ones and everything the
    /// buffer can hold.
    static func quickSaveLengths(window: Double) -> [Double] {
        [5, 10, 15, 20, 30].filter { $0 < window } + [window]
    }

    /// Which part of the footage the quick save takes, in seconds before now.
    ///
    /// The last `length` seconds the user has *seen*: the big picture runs `delay`
    /// seconds behind, so that is where the stretch ends — not at this very moment,
    /// which nobody has watched on the screen yet. Where the buffer does not reach
    /// back that far, the stretch moves towards now.
    static func quickSaveSpan(length: Double, delay: Double, buffered: Double) -> ClosedRange<Double> {
        let oldest = max(0, min(buffered, delay + length))
        return max(0, oldest - length)...oldest
    }

    static func saveButtonState(bufferFrameCount: Int, isSaving: Bool, justSaved: Bool = false) -> SaveButtonState {
        if isSaving { return .saving }
        if bufferFrameCount < minimumFramesToSave { return .preparing }
        return justSaved ? .saved : .ready
    }

    // MARK: - Live preview window

    /// How much the live window can be pinched smaller or larger.
    static let previewScaleRange: ClosedRange<CGFloat> = 0.8...3.0
    /// The centre of the live window stays this far from every edge.
    static let previewEdgeMargin: CGFloat = 80

    /// Where the live window sits until the user drags it: at the upper right of the
    /// picture, clear of the buttons and of the ground the athlete stands on.
    static func defaultPreviewPosition(in size: CGSize) -> CGPoint {
        size.width > size.height
            ? CGPoint(x: size.width * 0.695, y: size.height * 0.2)
            : CGPoint(x: size.width * 0.85, y: size.height * 0.28)
    }

    /// Keeps the centre of the live window on screen.
    static func clampPreviewPosition(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(point.x, previewEdgeMargin), size.width  - previewEdgeMargin),
            y: min(max(point.y, previewEdgeMargin), size.height - previewEdgeMargin)
        )
    }

    /// Size of the live window before pinching: upright for a portrait picture,
    /// wide for a landscape one or while there is no picture yet.
    static func previewBaseSize(imageSize: CGSize?) -> CGSize {
        guard let imageSize, imageSize.height > imageSize.width else {
            return CGSize(width: 160, height: 100)
        }
        return CGSize(width: 90, height: 160)
    }
}
