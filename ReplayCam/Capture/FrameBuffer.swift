import Foundation

/// Thread-safe rolling frame buffer backed by NSLock.
/// Frames are always appended in chronological order, enabling binary search.
nonisolated final class FrameBuffer: @unchecked Sendable {

    private var frames: [TimestampedFrame] = []
    private let lock = NSLock()
    private var keepSeconds: TimeInterval = 35.0
    private var earlyPurgeThreshold: Int = 1200
    private var appendCount = 0

    /// Set how much history to keep, for the frame rate actually being captured.
    func configure(maxDuration: TimeInterval, fps: Int) {
        lock.withLock {
            keepSeconds = maxDuration
            // Safety net in case the time-based purge ever falls behind.
            self.earlyPurgeThreshold = Int(maxDuration * Double(fps)) + fps * 4
        }
    }

    // MARK: - Public read-only properties

    /// How many seconds of history are kept.
    var maxDuration: TimeInterval {
        lock.withLock { keepSeconds }
    }

    var count: Int {
        lock.withLock { frames.count }
    }

    /// How many seconds of footage there are, from the oldest frame to the newest. Not up
    /// to "now": nothing is added while the camera is paused.
    var duration: TimeInterval {
        lock.withLock {
            guard let first = frames.first, let last = frames.last else { return 0 }
            return last.timestamp - first.timestamp
        }
    }

    /// Capture time of the oldest frame; nil while the buffer is empty.
    var oldestTimestamp: TimeInterval? {
        lock.withLock { frames.first?.timestamp }
    }

    /// Capture time of the newest frame; nil while the buffer is empty.
    var newestTimestamp: TimeInterval? {
        lock.withLock { frames.last?.timestamp }
    }

    // MARK: - Append + purge

    func append(_ frame: TimestampedFrame) {
        lock.withLock {
            frames.append(frame)
            appendCount += 1

            // Purge once per second (~30 frames) or when the array is very large.
            if appendCount % 30 == 0 || frames.count > earlyPurgeThreshold {
                purgeOldFrames(before: frame.timestamp - keepSeconds)
            }
        }
    }

    /// Drop all frames older than `cutoff`. Called inside the lock.
    private func purgeOldFrames(before cutoff: TimeInterval) {
        // Binary-search for the first frame that is still within the window.
        let idx = lowerBound(for: cutoff)
        guard idx > 0 else { return }
        if idx >= frames.count {
            frames.removeAll(keepingCapacity: true)
        } else {
            // replaceSubrange is O(n) too, but we avoid creating a new Array copy.
            frames.removeSubrange(0..<idx)
        }
    }

    // MARK: - Lookup

    /// Find the frame whose timestamp is closest to `target`.
    /// Uses binary search — O(log n) instead of the previous O(n) linear scan.
    func findFrame(nearTimestamp target: TimeInterval,
                   tolerance: TimeInterval = 0.5) -> TimestampedFrame? {
        lock.withLock {
            guard !frames.isEmpty else { return nil }

            let idx = lowerBound(for: target)   // first index where timestamp >= target

            // Candidates: the frame just before and the frame at idx
            let candidates: [TimestampedFrame]
            switch idx {
            case 0:             candidates = [frames[0]]
            case frames.count:  candidates = [frames[frames.count - 1]]
            default:            candidates = [frames[idx - 1], frames[idx]]
            }

            guard let best = candidates.min(by: {
                abs($0.timestamp - target) < abs($1.timestamp - target)
            }) else { return nil }

            return abs(best.timestamp - target) <= tolerance ? best : nil
        }
    }

    /// All frames at or after `startTime`, and up to `endTime` if there is one (for saving).
    func frames(since startTime: TimeInterval, until endTime: TimeInterval = .infinity) -> [TimestampedFrame] {
        lock.withLock {
            let first = lowerBound(for: startTime), end = lowerBound(for: endTime)
            guard first < end else { return [] }
            return Array(frames[first..<end])
        }
    }

    // MARK: - Memory pressure

    /// Trim the buffer to the most recent `seconds` seconds.
    /// Call this when the system reports low memory.
    func trimToLastSeconds(_ seconds: TimeInterval) {
        lock.withLock {
            let cutoff = CaptureClock.now - seconds
            purgeOldFrames(before: cutoff)
        }
    }

    /// Remove everything (camera switched, stopped, or interrupted).
    func clear() {
        lock.withLock { frames.removeAll(keepingCapacity: true) }
    }

    // MARK: - Binary search helper (called inside lock)

    /// Index of the first element whose timestamp is >= `target`.
    /// Assumes `frames` is sorted ascending by timestamp.
    private func lowerBound(for target: TimeInterval) -> Int {
        var lo = 0, hi = frames.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if frames[mid].timestamp < target { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}
