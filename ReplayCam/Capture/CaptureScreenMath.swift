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

/// The capture screen's rules and arithmetic. No camera, no UI.
nonisolated enum CaptureScreenMath {
    /// The save button stays disabled until the buffer holds this many frames.
    static let minimumFramesToSave = 10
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

    /// Which part of the footage the quick save takes, in seconds before the newest frame —
    /// which is now, or the moment the camera stopped if it is paused.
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
    /// The live window stays this far from the edges of the area it can be moved in.
    static let previewEdgeMargin: CGFloat = 8

    /// Where the centre of the live window is until the user drags it. Upright: at the
    /// right edge, where it covers least of the picture, below the two round buttons.
    /// Wide: at the upper right of the picture.
    static func defaultPreviewPosition(window: CGSize, screen: CGSize, area: CGRect) -> CGPoint {
        screen.width > screen.height
            ? CGPoint(x: screen.width * 0.695, y: screen.height * 0.2)
            : CGPoint(x: area.maxX - previewEdgeMargin - window.width / 2, y: area.minY + 118 + window.height / 2)
    }

    /// Keeps the whole live window inside `area` — in the middle if it is larger than that.
    static func clampPreviewPosition(_ point: CGPoint, window: CGSize, in area: CGRect) -> CGPoint {
        func inside(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            low < high ? value.clamped(to: low...high) : (low + high) / 2
        }
        let x = window.width / 2 + previewEdgeMargin, y = window.height / 2 + previewEdgeMargin
        return CGPoint(x: inside(point.x, area.minX + x, area.maxX - x),
                       y: inside(point.y, area.minY + y, area.maxY - y))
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
