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

/// What the save button can do right now.
nonisolated enum SaveButtonState: Equatable {
    /// Not enough frames in the buffer yet.
    case preparing
    case ready
    /// A clip is being written.
    case saving

    var title: String {
        switch self {
        case .preparing: return "準備中"
        case .ready:     return "儲存"
        case .saving:    return "儲存中"
        }
    }

    var isEnabled: Bool { self == .ready }
}

/// The capture screen's rules and arithmetic. No camera, no UI.
nonisolated enum CaptureScreenMath {
    /// The save button stays disabled until the buffer holds this many frames.
    static let minimumFramesToSave = 10
    /// Shortest clip that can be saved, in seconds.
    static let minimumSaveSeconds: Double = 3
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

    // MARK: - Sliders and saving

    /// The delays that can be chosen, given the longest one the buffer can serve.
    static func delayRange(maxDelay: Double) -> ClosedRange<Double> {
        minimumDelay...max(minimumDelay, maxDelay)
    }

    /// The clip lengths that can be chosen at the frame rate the camera is running at.
    static func saveRange(fps: Int) -> ClosedRange<Double> {
        minimumSaveSeconds...max(minimumSaveSeconds, CaptureFormatPicker.bufferSeconds(for: fps))
    }

    static func saveButtonState(bufferFrameCount: Int, isSaving: Bool) -> SaveButtonState {
        if isSaving { return .saving }
        return bufferFrameCount >= minimumFramesToSave ? .ready : .preparing
    }

    /// Seconds actually saved: what was asked for, but never more than is buffered.
    static func saveLength(requested: Double, bufferDuration: Double) -> Double {
        min(requested, bufferDuration)
    }

    // MARK: - Live preview window

    /// How much the live window can be pinched smaller or larger.
    static let previewScaleRange: ClosedRange<CGFloat> = 0.8...3.0
    /// The centre of the live window stays this far from every edge.
    static let previewEdgeMargin: CGFloat = 80

    /// Where the live window sits until the user drags it.
    static func defaultPreviewPosition(in size: CGSize) -> CGPoint {
        CGPoint(x: size.width * 0.85, y: size.height * 0.60)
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
