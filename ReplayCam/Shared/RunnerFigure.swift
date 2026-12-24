import SwiftUI

/// The app's illustration: a runner drawn from joint angles, so any moment of the
/// stride can be shown. Used as a row of successive moments (the way athletes were
/// first photographed in motion) and as a skeleton.
///
/// Lengths are in body heights, x to the right (the running direction), y down, and
/// the origin is on the ground below the hips.
nonisolated struct RunnerPose {
    struct Side {
        let shoulder, elbow, wrist, hip, knee, ankle, toe: CGPoint
    }

    let head: CGPoint
    let neck: CGPoint
    let near: Side
    let far: Side

    static let headRadius = 0.068

    /// The pose at `phase` of the stride: 0…1, over and over.
    init(phase: Double) {
        let beat = phase - phase.rounded(.down)
        // Highest in the air, lowest when the leg takes the weight.
        let hip = CGPoint(x: 0, y: -0.52 + 0.018 * cos(4 * .pi * (beat - 0.1)))
        let lean = 9.0
        func along(_ from: CGPoint, _ degrees: Double, _ length: Double) -> CGPoint {
            // 0° points straight down, positive turns forward.
            let a = degrees * .pi / 180
            return CGPoint(x: from.x + sin(a) * length, y: from.y + cos(a) * length)
        }
        let shoulder = along(hip, 180 - lean, 0.29)
        neck = along(hip, 180 - lean, 0.33)
        head = along(neck, 180 - lean - 4, 0.095)

        func side(_ p: Double, depth: Double) -> Side {
            let thigh = Self.value(p, Self.thighKeys), flex = Self.value(p, Self.kneeKeys)
            let hipJoint = CGPoint(x: hip.x + depth, y: hip.y)
            let knee = along(hipJoint, thigh, 0.245)
            let ankle = along(knee, thigh - flex, 0.235)
            let toe = along(ankle, thigh - flex + Self.value(p, Self.footKeys), 0.085)
            // The arm swings against the leg on its side.
            let arm = -8 + 52 * sin(2 * .pi * p)
            let shoulderJoint = CGPoint(x: shoulder.x + depth, y: shoulder.y)
            let elbow = along(shoulderJoint, arm, 0.165)
            let wrist = along(elbow, arm + 90 + 12 * sin(2 * .pi * p), 0.15)
            return Side(shoulder: shoulderJoint, elbow: elbow, wrist: wrist, hip: hipJoint, knee: knee, ankle: ankle, toe: toe)
        }
        near = side(beat, depth: -0.012)
        far = side(beat + 0.5, depth: 0.012)
    }

    // Angles over one stride of a sprint, from touching the ground (0) to touching it again (1).
    private static let thighKeys: [(Double, Double)] =
        [(0, 28), (0.10, 8), (0.25, -24), (0.35, -28), (0.50, 5), (0.65, 48), (0.78, 66), (0.90, 45)]
    private static let kneeKeys: [(Double, Double)] =
        [(0, 18), (0.10, 38), (0.25, 14), (0.35, 55), (0.50, 118), (0.65, 105), (0.78, 78), (0.90, 32)]
    private static let footKeys: [(Double, Double)] =
        [(0, 98), (0.10, 102), (0.25, 48), (0.35, 40), (0.50, 62), (0.65, 80), (0.78, 90), (0.90, 98)]

    /// Smooth value between the keys, joining up from the last one to the first.
    private static func value(_ p: Double, _ keys: [(Double, Double)]) -> Double {
        let t = p - p.rounded(.down), n = keys.count
        let i = (keys.lastIndex { $0.0 <= t }) ?? 0
        func key(_ k: Int) -> (Double, Double) {
            let turns = (Double(k) / Double(n)).rounded(.down)
            let m = k - Int(turns) * n
            return (keys[m].0 + turns, keys[m].1)
        }
        let (x0, y0) = key(i - 1), (x1, y1) = key(i), (x2, y2) = key(i + 1), (x3, y3) = key(i + 2)
        let u = (t - x1) / (x2 - x1)
        let m1 = (y2 - y0) / (x2 - x0) * (x2 - x1), m2 = (y3 - y1) / (x3 - x1) * (x2 - x1)
        let u2 = u * u, u3 = u2 * u
        return (2 * u3 - 3 * u2 + 1) * y1 + (u3 - 2 * u2 + u) * m1 + (-2 * u3 + 3 * u2) * y2 + (u3 - u2) * m2
    }

    // MARK: - As a silhouette

    /// The runner as one solid shape, `height` tall, standing at `foot`.
    func silhouette(height: CGFloat, at foot: CGPoint) -> Path {
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: foot.x + p.x * height, y: foot.y + p.y * height) }
        func limb(_ points: [CGPoint], _ width: CGFloat) -> Path {
            var line = Path()
            line.addLines(points.map(point))
            return line.strokedPath(StrokeStyle(lineWidth: width * height, lineCap: .round, lineJoin: .round))
        }
        var shape = limb([neck, CGPoint(x: (near.hip.x + far.hip.x) / 2, y: near.hip.y)], 0.105)
        for side in [far, near] {
            shape = shape
                .union(limb([side.hip, side.knee], 0.082))
                .union(limb([side.knee, side.ankle], 0.056))
                .union(limb([side.ankle, side.toe], 0.045))
                .union(limb([side.shoulder, side.elbow], 0.052))
                .union(limb([side.elbow, side.wrist], 0.042))
        }
        let r = Self.headRadius * height, c = point(head)
        return shape.union(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)))
    }
}
