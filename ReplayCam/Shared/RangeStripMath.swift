import CoreGraphics

// The arithmetic of the range strip — the film strip with a handle on each side of
// the chosen stretch, used by the instant replay and by the clip player. No UI here,
// so every rule can be tested on its own.
//
// Times are seconds from the strip's left end.

/// The parts of a range strip a finger can take hold of.
nonisolated enum RangeStripPart: Equatable {
    /// The handle where the chosen stretch begins.
    case start
    /// The handle where it ends.
    case end
    /// The line showing which moment is on screen.
    case playhead
}

/// Where things sit on a range strip.
nonisolated struct RangeStripLayout: Equatable {
    /// Width of the whole strip, both handles included.
    let width: CGFloat
    /// Length of time the strip stands for.
    let duration: Double
    /// Width of one handle.
    var handleWidth: CGFloat = 16

    /// How far a handle can be caught inside the chosen stretch.
    static let innerReach: CGFloat = 14
    /// A handle caught within this distance of its edge does not jump to the finger.
    static let gripReach: CGFloat = 30

    /// Width of the pictures. They leave room for a handle at both ends, so a handle
    /// always sits next to the footage it selects and never covers it.
    var trackWidth: CGFloat { max(0, width - 2 * handleWidth) }

    func x(of time: Double) -> CGFloat {
        guard duration > 0 else { return handleWidth }
        return handleWidth + trackWidth * CGFloat((time / duration).clamped(to: 0...1))
    }

    func time(atX x: CGFloat) -> Double {
        guard trackWidth > 0 else { return 0 }
        return duration * Double(((x - handleWidth) / trackWidth).clamped(to: 0...1))
    }

    /// What a finger put down at `x` takes hold of: the playhead inside the chosen
    /// stretch, otherwise the handle on that side. There is no spot that does nothing.
    func part(atX x: CGFloat, range: ClosedRange<Double>) -> RangeStripPart {
        let left = self.x(of: range.lowerBound), right = self.x(of: range.upperBound)
        // The handles reach a little way in, to be easy to catch, but always leave
        // the middle of the stretch to the playhead.
        let reach = min(Self.innerReach, (right - left) / 3)
        if x < left + reach { return .start }
        if x > right - reach { return .end }
        return .playhead
    }
}

/// One finger moving one part of the strip.
nonisolated struct RangeStripDrag: Equatable {
    let part: RangeStripPart
    /// How far the finger is from the edge it holds. Kept for the whole drag, so a
    /// handle caught off-centre does not jump. A handle that was far away from the
    /// finger comes to it instead.
    private let grip: CGFloat

    init(touchX: CGFloat, range: ClosedRange<Double>, layout: RangeStripLayout) {
        part = layout.part(atX: touchX, range: range)
        let distance: CGFloat
        switch part {
        case .start:    distance = touchX - layout.x(of: range.lowerBound)
        case .end:      distance = touchX - layout.x(of: range.upperBound)
        case .playhead: distance = 0
        }
        grip = abs(distance) <= RangeStripLayout.gripReach ? distance : 0
    }

    /// The time the held part should move to when the finger is at `x`.
    func time(atX x: CGFloat, layout: RangeStripLayout) -> Double {
        layout.time(atX: x - grip)
    }
}

/// The rules for the chosen stretch itself.
nonisolated enum RangeRules {

    /// `range` after one of its handles was moved to `time`. It stays inside `limits`
    /// (where there is footage) and keeps at least `minimum` seconds.
    static func moving(_ part: RangeStripPart, of range: ClosedRange<Double>, to time: Double,
                       limits: ClosedRange<Double>, minimum: Double) -> ClosedRange<Double> {
        guard limits.upperBound - limits.lowerBound > minimum else { return limits }
        switch part {
        case .start:
            let highest = max(limits.lowerBound, range.upperBound - minimum)
            return time.clamped(to: limits.lowerBound...highest)...range.upperBound
        case .end:
            let lowest = min(limits.upperBound, range.lowerBound + minimum)
            return range.lowerBound...time.clamped(to: lowest...limits.upperBound)
        case .playhead:
            return range
        }
    }

    /// A stretch of `length` seconds that begins at `time`, cut short at the end of
    /// the footage but never shorter than `minimum`.
    static func starting(at time: Double, length: Double,
                         limits: ClosedRange<Double>, minimum: Double) -> ClosedRange<Double> {
        guard limits.upperBound - limits.lowerBound > minimum else { return limits }
        let start = time.clamped(to: limits.lowerBound...(limits.upperBound - minimum))
        return start...min(limits.upperBound, start + max(length, minimum))
    }

    /// Where playback has got to after `elapsed` real seconds at `rate`, going round
    /// inside `range`. It begins again exactly at the start of the range.
    static func advanced(_ position: Double, by elapsed: Double, rate: Double,
                         in range: ClosedRange<Double>) -> Double {
        let next = position + max(0, elapsed) * rate
        return next < range.lowerBound || next >= range.upperBound ? range.lowerBound : next
    }

    /// Where playback goes on after the end handle was moved: a little before the
    /// new end, so the user sees how the stretch now finishes.
    static func positionToCheckEnd(of range: ClosedRange<Double>, seconds: Double = 1.5) -> Double {
        max(range.lowerBound, range.upperBound - seconds)
    }
}
