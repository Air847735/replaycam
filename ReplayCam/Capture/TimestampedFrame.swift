import CoreMedia
import Foundation

nonisolated struct TimestampedFrame: Sendable {
    let jpegData: Data
    /// Capture time in seconds on the host clock (see `CaptureClock`).
    let timestamp: TimeInterval
}

/// The single time base used for buffered frames.
///
/// This is the host clock — monotonic (never jumps when the wall clock is adjusted)
/// and the same clock the capture session stamps sample buffers with, so a frame's
/// timestamp is the moment it was actually captured, not the moment we got around
/// to processing it.
nonisolated enum CaptureClock {
    static var now: TimeInterval {
        CMClockGetTime(CMClockGetHostTimeClock()).seconds
    }
}
