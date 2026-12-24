import Foundation

// The analysis as the page shows it: angles over the length of a clip, the scale they
// are drawn at, and the frame that belongs to a moment. No drawing here.

/// One joint angle over the length of a clip: the samples where the joint was
/// recognised, in time order, split into unbroken runs so that no line is drawn
/// across frames where it was not.
nonisolated struct AngleSeries: Equatable {
    struct Point: Equatable {
        let time: Double
        let degrees: Double
        /// Which unbroken run of recognised frames this sample belongs to.
        let run: Int
    }

    private(set) var points: [Point] = []
    /// The latest frame had no such angle.
    private var isBroken = false

    init() {}

    init(_ kind: JointAngleKind, in frames: [FrameAnalysis]) {
        for frame in frames { add(frame.angle(kind), at: frame.time) }
    }

    /// Adds the angle of the next frame; nil or not valid when it was not recognised.
    mutating func add(_ angle: JointAngle?, at time: Double) {
        guard let angle, angle.isValid else { isBroken = true; return }
        let last = points.last?.run ?? 0
        points.append(Point(time: time, degrees: angle.degrees, run: isBroken && !points.isEmpty ? last + 1 : last))
        isBroken = false
    }

    struct Extent: Equatable {
        let smallest: Point
        let largest: Point
        let average: Double
    }

    /// Smallest, largest and average angle within `stretch`; nil when the joint was
    /// never recognised there.
    func extent(in stretch: ClosedRange<Double>) -> Extent? {
        let inside = points.filter { stretch.contains($0.time) }
        guard let smallest = inside.min(by: { $0.degrees < $1.degrees }),
              let largest = inside.max(by: { $0.degrees < $1.degrees }) else { return nil }
        return Extent(smallest: smallest, largest: largest,
                      average: inside.map(\.degrees).reduce(0, +) / Double(inside.count))
    }
}

/// All eight angles over the length of a clip, as far as it has been analysed.
nonisolated struct AngleCurves {
    private var series: [JointAngleKind: AngleSeries] = [:]

    init() {}

    init(_ frames: [FrameAnalysis]) {
        for frame in frames { add(frame) }
    }

    mutating func add(_ frame: FrameAnalysis) {
        for kind in JointAngleKind.allCases { series[kind, default: AngleSeries()].add(frame.angle(kind), at: frame.time) }
    }

    subscript(_ kind: JointAngleKind) -> AngleSeries { series[kind] ?? AngleSeries() }

    /// The scale for both sides of a joint, so that left and right can be compared.
    func scale(for pair: JointPair) -> AngleScale {
        AngleScale(showing: (self[pair.left].points + self[pair.right].points).map(\.degrees))
    }
}

/// Which angles a chart shows from bottom to top.
nonisolated struct AngleScale: Equatable {
    let bounds: ClosedRange<Double>

    /// Never less than this from bottom to top: a joint that hardly moves should look like it.
    static let smallestSpan = 45.0

    /// Round values just outside the given ones, within 0…180.
    init(showing degrees: [Double]) {
        guard let min = degrees.min(), let max = degrees.max() else { bounds = 0...180; return }
        var low = (((min - 3) / 15).rounded(.down) * 15).clamped(to: 0...180)
        var high = (((max + 3) / 15).rounded(.up) * 15).clamped(to: 0...180)
        while high - low < Self.smallestSpan {
            if low > 0 { low -= 15 }
            if high < 180, high - low < Self.smallestSpan { high += 15 }
        }
        bounds = low...high
    }

    /// 0 at the bottom, 1 at the top.
    func height(of degrees: Double) -> Double {
        ((degrees - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)).clamped(to: 0...1)
    }

    /// Where to draw lines across the chart: two to four round values inside it.
    var lines: [Double] {
        let span = bounds.upperBound - bounds.lowerBound
        let step: Double = span <= 60 ? 15 : span <= 120 ? 30 : 45
        return stride(from: 0, through: 180, by: step).filter { $0 > bounds.lowerBound && $0 < bounds.upperBound }
    }
}

nonisolated extension FrameAnalysis {
    /// Nil when nobody was recognised in this frame.
    func angle(_ kind: JointAngleKind) -> JointAngle? { angles.first { $0.kind == kind } }
}

nonisolated extension Array where Element == FrameAnalysis {
    /// The analysed frame closest in time to `time` — nil if even that one is too far away
    /// to say anything about it. (Analysed pictures are about a tenth of a second apart.
    /// Where a part of the video could not be read, the last skeleton before it must not
    /// stay on screen as if it belonged there.)
    func nearest(to time: Double) -> FrameAnalysis? {
        guard let nearest = self.min(by: { abs($0.time - time) < abs($1.time - time) }),
              abs(nearest.time - time) <= 0.2 else { return nil }
        return nearest
    }
}
