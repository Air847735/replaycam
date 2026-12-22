import Foundation

/// One joint angle over the length of a clip, ready for the chart: the samples
/// where the joint was recognised, in time order, split into unbroken runs so
/// the line is not drawn across frames where it was not recognised.
nonisolated struct AngleSeries {
    struct Point: Identifiable, Equatable {
        /// Position in the series.
        let id: Int
        let time: Double
        let degrees: Double
        /// Which unbroken run of recognised frames this sample belongs to.
        let segment: Int
    }

    let points: [Point]

    init(angleName: String, analyses: [FrameAnalysis]) {
        var result: [Point] = []
        var segment = 0
        var previousWasValid = false
        for frame in analyses {
            let angle = frame.angles.first(where: { $0.name == angleName })
            let valid = angle?.isValid == true
            if valid, let angle {
                if !previousWasValid && !result.isEmpty { segment += 1 }
                result.append(Point(id: result.count, time: frame.time,
                                    degrees: angle.degrees, segment: segment))
            }
            previousWasValid = valid
        }
        points = result
    }

    /// Smallest, largest and average angle; nil when the joint was never recognised.
    var stats: (min: Double, max: Double, avg: Double)? {
        let values = points.map(\.degrees)
        guard let min = values.min(), let max = values.max() else { return nil }
        return (min, max, values.reduce(0, +) / Double(values.count))
    }

    /// When the angle was smallest / largest.
    var timeOfMinimum: Double? { points.min(by: { $0.degrees < $1.degrees })?.time }
    var timeOfMaximum: Double? { points.max(by: { $0.degrees < $1.degrees })?.time }

    /// Time of the last recognised sample.
    var lastTime: Double? { points.last?.time }

    /// The sample closest in time to `time`.
    func nearest(to time: Double) -> Point? {
        points.min(by: { abs($0.time - time) < abs($1.time - time) })
    }
}

nonisolated extension Array where Element == FrameAnalysis {
    /// The analysed frame closest in time to `time`.
    func nearest(to time: Double) -> FrameAnalysis? {
        self.min(by: { abs($0.time - time) < abs($1.time - time) })
    }
}

/// How a joint angle is colour-coded on the angle cards.
nonisolated enum AngleBand: Equatable {
    /// Under 90°.
    case sharp
    /// 90° up to 120°.
    case bent
    /// 120° up to 160°.
    case open
    /// 160° and above.
    case straight

    init(degrees: Double) {
        switch degrees {
        case ..<90:  self = .sharp
        case ..<120: self = .bent
        case ..<160: self = .open
        default:     self = .straight
        }
    }
}
