import CoreGraphics
import Foundation
import simd

/// How fast the joints move, in metres per second. No detector, no UI.
///
/// Measured in the picture: the camera has to stand still, and movement straight towards it
/// or away from it does not count. How many metres a pixel is comes from the body itself
/// (`metresPerPixel`); the model takes everybody to be of about average height.
///
/// Only ten pictures a second are analysed, so the peak of a very fast movement is cut off.
/// Measured with drawn people whose true speed is known (2026-12-24): somebody moving evenly
/// comes out 7 % too slow; of the top speeds of a runner, about 80 % are found for the wrists and
/// elbows, 80–90 % for the knees and 60–80 % for the ankles, and a single moment is off by 20–30 %.
/// With thirty pictures a second more than 90 % of the top speeds would be found, but a single
/// moment would hardly be closer: the model places the joints a little differently every time.
/// Acceleration, worked out from the same pictures, is off by 55–60 % (with thirty a second
/// still by about 40 % and more): that is why there is none.
nonisolated enum JointSpeeds {
    /// How many analysed pictures before and after a moment its speeds are worked out from.
    static let reach = 2

    /// Pictures further apart than this, in seconds, are not compared: there a part of the
    /// video could not be read.
    static let longestGap = 0.25

    /// Joints that move together. The model can mix up left and right only for a whole arm or leg.
    private static let limbs: [[JointPair]] = [[.shoulder], [.elbow, .wrist], [.hip], [.knee, .ankle]]

    /// The speed of each joint in the frame at `index`. A joint is left out where it was not
    /// recognised in that picture, the one before and the one after.
    static func compute(at index: Int, in frames: [FrameAnalysis]) -> [CocoKeypoint: Double] {
        let before = pictures(from: index, step: -1, in: frames), after = pictures(from: index, step: 1, in: frames)
        guard !before.isEmpty, !after.isEmpty else { return [:] }
        let window = before.reversed() + [frames[index]] + after, now = before.count
        guard let scale = median(window.compactMap(metresPerPixel)) else { return [:] }

        var speeds: [CocoKeypoint: Double] = [:]
        for limb in limbs {
            let mixedUp = limb.count > 1 ? mixedUpPicture(of: limb, in: window) : nil
            for (joint, other) in limb.flatMap({ [($0.left, $0.right), ($0.right, $0.left)] }) {
                let track = window.indices.map { place(of: $0 == mixedUp ? other : joint, in: window[$0]) }
                guard track[now] != nil, track[now - 1] != nil, track[now + 1] != nil else { continue }
                var times: [Double] = [], places: [SIMD2<Double>] = []
                for (frame, place) in zip(window, track) {
                    guard let place else { continue }
                    times.append(frame.pictureTime - window[now].pictureTime)
                    places.append(place)
                }
                guard let weights = slopeWeights(times) else { continue }
                let velocity = zip(weights, places).reduce(SIMD2<Double>.zero) { $0 + $1.0 * $1.1 }
                let speed = simd_length(velocity) * scale
                if speed.isFinite { speeds[joint] = speed }
            }
        }
        return speeds
    }

    /// The analysed pictures next to the one at `index` in one direction, nearest first. A
    /// video with few pictures a second gives the same one twice: that counts only once.
    private static func pictures(from index: Int, step: Int, in frames: [FrameAnalysis]) -> [FrameAnalysis] {
        var found: [FrameAnalysis] = [], last = frames[index]
        for distance in 1...reach {
            guard frames.indices.contains(index + step * distance) else { break }
            let next = frames[index + step * distance], apart = abs(next.pictureTime - last.pictureTime)
            if apart > longestGap { break }
            if apart < 0.001 { continue }
            found.append(next)
            last = next
        }
        return found
    }

    /// Where a joint is in the picture, in pixels; nil if that is not certain enough.
    private static func place(of joint: CocoKeypoint, in frame: FrameAnalysis) -> SIMD2<Double>? {
        guard let found = frame.poses.first?.keypoints[joint.rawValue],
              found.confidence > JointAngles.minimumConfidence else { return nil }
        return SIMD2(Double(found.x * frame.imageSize.width), Double(found.y * frame.imageSize.height))
    }

    // MARK: - Left taken for right

    /// The picture of `window` in which the model took the left arm or leg for the right one.
    ///
    /// With people seen from the side this keeps happening, for one picture at a time. The foot
    /// then seems to jump forwards and back again, faster than anybody can move it. Measured
    /// (2026-12-24) with somebody running slowly: with the sides put right, the top speed of the
    /// ankles comes out as 106 % of the true one instead of 120 %.
    ///
    /// Only one picture at a time is ever put right, and only if that makes the movement far
    /// smoother. With more than one, the legs of a sprinter were exchanged although all was well.
    private static func mixedUpPicture(of limb: [JointPair], in window: [FrameAnalysis]) -> Int? {
        // Only pictures that show both sides can be compared.
        let shown = window.indices.filter { index in
            limb.allSatisfy { place(of: $0.left, in: window[index]) != nil && place(of: $0.right, in: window[index]) != nil }
        }
        guard shown.count > 2 else { return nil }

        /// How much the joints change their velocity from picture to picture, if the sides are
        /// exchanged in one of the pictures.
        func roughness(exchanging odd: Int?) -> Double {
            var sum = 0.0
            for (joint, other) in limb.flatMap({ [($0.left, $0.right), ($0.right, $0.left)] }) {
                let track = shown.compactMap { place(of: $0 == odd ? other : joint, in: window[$0]) }
                for i in 1..<(shown.count - 1) {
                    let since = window[shown[i]].pictureTime - window[shown[i - 1]].pictureTime
                    let until = window[shown[i + 1]].pictureTime - window[shown[i]].pictureTime
                    sum += simd_length_squared((track[i + 1] - track[i]) / until - (track[i] - track[i - 1]) / since)
                }
            }
            return sum
        }
        let exchanged = shown.map { (picture: $0, roughness: roughness(exchanging: $0)) }
        guard let best = exchanged.min(by: { $0.roughness < $1.roughness }),
              best.roughness < 0.35 * roughness(exchanging: nil) else { return nil }
        return best.picture
    }

    // MARK: - From pixels to metres

    /// How many metres one pixel is where the person stands: the size of the body in the
    /// picture compared with the size of its 3D skeleton, which is in metres. Nil when too
    /// little of the body is certain.
    static func metresPerPixel(_ frame: FrameAnalysis) -> Double? {
        guard let pose = frame.poses.first else { return nil }
        // (in the picture, in metres), both with y pointing up.
        let joints = pose.keypoints.compactMap { joint -> (SIMD2<Double>, SIMD2<Double>)? in
            guard joint.confidence >= 0.5, let world = joint.worldPos else { return nil }
            return (SIMD2(Double(joint.x * frame.imageSize.width), -Double(joint.y * frame.imageSize.height)),
                    SIMD2(Double(world.x), Double(world.y)))
        }
        guard joints.count >= 6 else { return nil }
        let count = Double(joints.count)
        let middle = joints.reduce((SIMD2<Double>.zero, SIMD2<Double>.zero)) { ($0.0 + $1.0 / count, $0.1 + $1.1 / count) }
        var together = 0.0, spread = 0.0
        for (picture, world) in joints {
            together += simd_dot(picture - middle.0, world - middle.1)
            spread += simd_length_squared(picture - middle.0)
        }
        guard spread > 0, together > 0 else { return nil }
        return together / spread
    }

    private static func median(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.sorted()[values.count / 2]
    }

    // MARK: - From places to speed

    /// How much each sample counts towards the rate of change at time 0. That is the slope,
    /// there, of the smooth curve (up to the third power) that fits all samples best: it follows
    /// a fast movement better than "distance from one picture to the next", and one badly
    /// placed joint does less harm.
    static func slopeWeights(_ times: [Double]) -> [Double]? {
        let unit = times.map(abs).max() ?? 0
        guard unit > 0 else { return nil }
        let t = times.map { $0 / unit }, terms = min(4, times.count)
        // The normal equations of the fit, solved for the term that is the slope.
        var rows: [[Double]] = (0..<terms).map { row in
            var equation: [Double] = (0..<terms).map { column in
                t.map { pow($0, Double(row + column)) }.reduce(0, +)
            }
            equation.append(row == 1 ? 1 : 0)
            return equation
        }
        for column in 0..<terms {
            guard let best = (column..<terms).max(by: { abs(rows[$0][column]) < abs(rows[$1][column]) }),
                  abs(rows[best][column]) > 1e-9 else { return nil }
            rows.swapAt(column, best)
            for row in 0..<terms where row != column {
                let factor = rows[row][column] / rows[column][column]
                for k in column...terms { rows[row][k] -= factor * rows[column][k] }
            }
        }
        return t.map { time in
            var weight = 0.0
            for term in 0..<terms { weight += rows[term][terms] / rows[term][term] * pow(time, Double(term)) }
            return weight / unit
        }
    }
}
