import Foundation

/// The instant replay's rules as plain functions — no camera, no playback, no screen.
///
/// The film strip under the picture stands for as many seconds as the buffer can
/// hold. Its right end is the moment the replay was opened; footage that has not been
/// collected yet leaves the left part empty. Times are seconds from the left end.
nonisolated enum ReplayMath {
    /// The shortest stretch that can be chosen.
    static let minimumSeconds = 1.0
    /// Length of the stretch a replay opens with.
    static let suggestedSeconds = 8.0
    /// A pause between two ticks longer than this is not playback time (the app was
    /// in the background, or playback has only just been started again).
    static let longestTick = 0.25

    /// Whether there is enough in the buffer to be worth replaying.
    static func canReplay(bufferDuration: Double) -> Bool {
        bufferDuration >= minimumSeconds + 0.5
    }

    /// Where on a strip `window` seconds long there is footage, when the newest
    /// `footage` seconds of it have been collected.
    static func limits(window: Double, footage: Double) -> ClosedRange<Double> {
        max(0, window - footage)...window
    }

    /// The stretch a replay opens with: the last seconds the user saw on the delayed
    /// picture, which ran `delay` seconds behind. That is what they just watched and
    /// want to see again. All of the footage, while there is too little for that.
    static func suggestedRange(limits: ClosedRange<Double>, delay: Double) -> ClosedRange<Double> {
        let end = limits.upperBound - max(0, delay)
        guard end - limits.lowerBound >= minimumSeconds else { return limits }
        return max(limits.lowerBound, end - suggestedSeconds)...end
    }

    /// The frame to show for `timestamp`: the one captured closest to it. (The closest,
    /// not the latest: the clock that drives playback and the camera's own then may be
    /// a little out of step without frames being skipped and repeated.)
    static func frameIndex(nearest timestamp: TimeInterval, in frames: [TimestampedFrame]) -> Int? {
        guard !frames.isEmpty else { return nil }
        var lo = 0, hi = frames.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if frames[mid].timestamp < timestamp { lo = mid + 1 } else { hi = mid }
        }
        if lo == 0 { return 0 }
        if lo == frames.count { return frames.count - 1 }
        return timestamp - frames[lo - 1].timestamp <= frames[lo].timestamp - timestamp ? lo - 1 : lo
    }
}
