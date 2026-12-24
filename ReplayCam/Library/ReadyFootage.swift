import Foundation

/// How much of a video can be played already while it is still being worked on: by the
/// skeleton analysis, which goes through it from the beginning to the end.
///
/// Playback must not get ahead of that. It begins — and goes on, after it had to wait —
/// when it will get through to the end in one go, judged by how fast the work has been
/// getting on. (Rules only: the caller says what time it is.)
nonisolated struct ReadyFootage: Equatable {
    /// Everything before this moment of the video is ready.
    private(set) var until = 0.0
    /// Seconds of video that get ready in one second; 0 while that is not known yet.
    private(set) var pace = 0.0

    private struct Mark: Equatable { let moment, clock: Double }
    /// The last few moments that were reached, and when.
    private var marks: [Mark] = []

    /// At least this much has to be ready ahead of the picture on screen, in seconds of video.
    static let lead = 0.3
    /// The work may get this much slower than it has been: playing the video takes some of
    /// the power too.
    static let caution = 1.2

    /// The work has got as far as `moment` of the video, at `clock` (in seconds).
    mutating func reach(_ moment: Double, at clock: Double) {
        until = max(until, moment)
        marks.append(Mark(moment: moment, clock: clock))
        if marks.count > 10 { marks.removeFirst() }
        guard marks.count >= 4, let first = marks.first, clock > first.clock else { return }
        pace = (moment - first.moment) / (clock - first.clock)
    }

    /// Whether the video can be played from `position` to `end` without having to wait.
    func lasts(from position: Double, to end: Double, at speed: Double) -> Bool {
        if until >= end { return true }
        guard until >= position + Self.lead, pace > 0 else { return false }
        return (end - until) / pace * Self.caution <= (end - position) / speed
    }
}
