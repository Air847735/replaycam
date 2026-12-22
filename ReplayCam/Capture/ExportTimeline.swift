import Foundation

/// Maps captured frames (which may have gaps where the camera dropped frames)
/// onto a constant-frame-rate output timeline.
///
/// Output slot `k` plays at `k / fps` seconds. Each slot shows the most recent
/// frame captured at or before that moment, so a dropped frame becomes a
/// repeated picture instead of silently shortening (speeding up) the clip.
nonisolated enum ExportTimeline {

    /// Safety cap so a corrupt timestamp can never produce an enormous file.
    static let maxSeconds = 60

    /// - Parameter timestamps: capture times in seconds, ascending.
    /// - Returns: for every output slot, the index into `timestamps` to show.
    static func sourceIndices(timestamps: [TimeInterval], fps: Int) -> [Int] {
        guard let first = timestamps.first, let last = timestamps.last, fps > 0 else { return [] }

        let rate = Double(fps)
        let span = max(0, last - first)
        let slots = min(Int((span * rate).rounded()) + 1, fps * maxSeconds)
        // Slack absorbs normal timestamp jitter. Kept under half a frame so that a
        // source running at exactly twice the output rate is sampled evenly.
        let slack = 0.4 / rate

        var result: [Int] = []
        result.reserveCapacity(slots)
        var j = 0
        for k in 0..<slots {
            let target = first + Double(k) / rate
            // Advance to the latest frame captured by this slot's time.
            while j + 1 < timestamps.count, timestamps[j + 1] <= target + slack { j += 1 }
            result.append(j)
        }
        return result
    }
}
