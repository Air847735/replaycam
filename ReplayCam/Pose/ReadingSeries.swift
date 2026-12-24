import Foundation

// The analysis as the page shows it: angles and speeds over the length of a clip, the scale
// they are drawn at, and the frame that belongs to a moment. No drawing here.

/// One reading over the length of a clip: the samples where the joint was recognised, in time
/// order, split into unbroken runs so that no line is drawn across frames where it was not.
nonisolated struct ReadingSeries: Equatable {
    struct Point: Equatable {
        let time: Double
        /// Degrees, or metres per second.
        let value: Double
        /// Which unbroken run of recognised frames this sample belongs to.
        let run: Int
    }

    private(set) var points: [Point] = []
    /// From the smallest to the largest value.
    private(set) var bounds: ClosedRange<Double>?
    /// The latest frame had no such value.
    private var isBroken = false

    /// Adds what was measured in the next frame; nil when the joint was not recognised.
    mutating func add(_ value: Double?, at time: Double) {
        guard let value else { isBroken = true; return }
        let last = points.last?.run ?? 0
        points.append(Point(time: time, value: value, run: isBroken && !points.isEmpty ? last + 1 : last))
        bounds = min(value, bounds?.lowerBound ?? value)...max(value, bounds?.upperBound ?? value)
        isBroken = false
    }

    /// The value in the frame at exactly this time.
    func value(at time: Double) -> Double? {
        var low = 0, high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].time < time { low = middle + 1 } else { high = middle }
        }
        return low < points.count && points[low].time == time ? points[low].value : nil
    }

    struct Extent: Equatable {
        let smallest: Point
        let largest: Point
        let average: Double
    }

    /// Smallest, largest and average value within `stretch`; nil when the joint was never
    /// recognised there.
    func extent(in stretch: ClosedRange<Double>) -> Extent? {
        let inside = points.filter { stretch.contains($0.time) }
        guard let smallest = inside.min(by: { $0.value < $1.value }),
              let largest = inside.max(by: { $0.value < $1.value }) else { return nil }
        return Extent(smallest: smallest, largest: largest,
                      average: inside.map(\.value).reduce(0, +) / Double(inside.count))
    }
}

/// All angles and speeds over the length of a clip, as far as it has been analysed.
nonisolated struct ReadingCurves {
    private var series: [Reading: ReadingSeries] = [:]
    /// The latest frames: a speed is known only once the frames after it are there.
    private var latest: [FrameAnalysis] = []

    init() {}

    /// The curves of a clip that has been analysed to its end.
    init(_ frames: [FrameAnalysis]) {
        for frame in frames { add(frame) }
        for index in latest.indices.suffix(JointSpeeds.reach) { addSpeeds(at: index) }
    }

    mutating func add(_ frame: FrameAnalysis) {
        for kind in JointAngleKind.allCases {
            let angle = frame.angle(kind)
            series[Reading(measure: .angle, joint: kind.joints.1), default: ReadingSeries()]
                .add(angle?.isValid == true ? angle?.degrees : nil, at: frame.time)
        }
        latest.append(frame)
        if latest.count > JointSpeeds.reach { addSpeeds(at: latest.count - 1 - JointSpeeds.reach) }
        if latest.count > 2 * JointSpeeds.reach { latest.removeFirst() }
    }

    private mutating func addSpeeds(at index: Int) {
        let speeds = JointSpeeds.compute(at: index, in: latest)
        for reading in Reading.all where reading.measure == .speed {
            series[reading, default: ReadingSeries()].add(speeds[reading.joint], at: latest[index].time)
        }
    }

    subscript(_ reading: Reading) -> ReadingSeries { series[reading] ?? ReadingSeries() }

    /// One scale for everything in a row, so that left and right can be compared.
    func scale(for row: ReadingRow) -> ReadingScale {
        let bounds = row.readings.compactMap { self[$0].bounds }
        return ReadingScale(of: row.measure, showing: bounds.flatMap { [$0.lowerBound, $0.upperBound] })
    }
}

/// Which values a chart shows from bottom to top, and where it draws lines across.
nonisolated struct ReadingScale: Equatable {
    let bounds: ClosedRange<Double>
    /// Round values inside the bounds.
    let lines: [Double]

    init(of measure: Measure, showing values: [Double]) {
        switch measure {
        case .angle: (bounds, lines) = Self.angles(values)
        case .speed: (bounds, lines) = Self.speeds(values)
        }
    }

    /// 0 at the bottom, 1 at the top.
    func height(of value: Double) -> Double {
        ((value - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)).clamped(to: 0...1)
    }

    /// Never less than this from bottom to top: a joint that hardly moves should look like it.
    static let fewestDegrees = 45.0, lowestTopSpeed = 1.0

    /// Round values just outside the given ones, within 0…180. Two to four lines.
    private static func angles(_ values: [Double]) -> (ClosedRange<Double>, [Double]) {
        var low = 0.0, high = 180.0
        if let min = values.min(), let max = values.max() {
            low = (((min - 3) / 15).rounded(.down) * 15).clamped(to: 0...180)
            high = (((max + 3) / 15).rounded(.up) * 15).clamped(to: 0...180)
            while high - low < fewestDegrees {
                if low > 0 { low -= 15 }
                if high < 180, high - low < fewestDegrees { high += 15 }
            }
        }
        let step: Double = high - low <= 60 ? 15 : high - low <= 120 ? 30 : 45
        return (low...high, stride(from: 0, through: 180, by: step).filter { $0 > low && $0 < high })
    }

    /// From standing still to a round value just above the highest. One to three lines.
    private static func speeds(_ values: [Double]) -> (ClosedRange<Double>, [Double]) {
        let highest = max(lowestTopSpeed, (values.max() ?? 0) * 1.05)
        let step = [0.5, 1, 2, 5, 10, 20].first { highest / $0 <= 4 } ?? 50
        let top = (highest / step).rounded(.up) * step
        return (0...top, Array(stride(from: step, to: top - step / 2, by: step)))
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
