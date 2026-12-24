import Foundation

/// The timing rules of the capture pipeline as plain functions — no camera, no
/// threads, no screen — so each one can be tested on its own.
nonisolated enum FrameTiming {
    /// A pause between frames longer than this counts as an interruption.
    static let gapLimit: TimeInterval = 1.0
    /// A capture time further than this from "now" is not believed.
    static let plausibleWindow: TimeInterval = 1.0
    /// Added to a timestamp that would otherwise not be later than the previous one.
    static let minimumStep: TimeInterval = 0.0001

    /// Screen refresh targets, in updates per second. Updates are tied to camera
    /// frames ("every Nth frame") rather than to a timer, so they stay perfectly
    /// even: a time threshold that doesn't divide the camera's frame interval
    /// silently skips frames.
    static let delayedDisplayFPS = 30
    static let liveDisplayFPS = 15
    /// The image caches are emptied once every this many frames (about 10 s at 30 fps).
    static let cacheFlushInterval = 300
    /// How many pictures the film strip shows when the buffer is full.
    static let stripPictureCount = 12

    /// Seconds between two pictures on the film strip.
    static func stripInterval(bufferSeconds: TimeInterval) -> TimeInterval {
        bufferSeconds / Double(stripPictureCount)
    }

    /// When a frame was really captured: the camera's own timestamp (`pts`), or the
    /// moment it arrived (`now`) if that timestamp is unusable. Both are host-clock
    /// seconds; a timestamp far from `now` means it came from some other clock.
    static func captureTime(pts: TimeInterval, now: TimeInterval) -> TimeInterval {
        (pts.isFinite && abs(now - pts) < plausibleWindow) ? pts : now
    }

    /// "Refresh the screen every Nth camera frame": N for a camera running at
    /// `captureFPS` and a picture that should update `displayFPS` times a second.
    static func displayStride(captureFPS: Int, displayFPS: Int) -> Int {
        max(1, captureFPS / displayFPS)
    }

    /// True when frames have been arriving but none has for longer than `gapLimit`.
    /// `lastArrival` is 0 while the camera has not delivered anything yet.
    static func isStalled(lastArrival: TimeInterval, now: TimeInterval) -> Bool {
        lastArrival > 0 && now - lastArrival > gapLimit
    }
}

/// Gives every frame the timestamp it is stored under and notices interruptions.
/// Timestamps it hands out are strictly ascending, which `FrameBuffer` relies on.
nonisolated struct FrameClock {
    nonisolated struct Stamp: Equatable {
        /// Timestamp to store the frame under.
        let time: TimeInterval
        /// The camera had stopped for a while before this frame. What was buffered
        /// no longer leads up to "now", so the caller should start collecting afresh.
        let followsGap: Bool
    }

    /// Timestamp of the most recent frame (0 = none since the last reset).
    private(set) var lastTimestamp: TimeInterval = 0

    mutating func stamp(pts: TimeInterval, now: TimeInterval) -> Stamp {
        var time = FrameTiming.captureTime(pts: pts, now: now)
        let followsGap = lastTimestamp > 0 && time - lastTimestamp > FrameTiming.gapLimit
        // Never let timestamps go backwards.
        if time <= lastTimestamp { time = lastTimestamp + FrameTiming.minimumStep }
        lastTimestamp = time
        return Stamp(time: time, followsGap: followsGap)
    }

    mutating func reset() {
        lastTimestamp = 0
    }
}
