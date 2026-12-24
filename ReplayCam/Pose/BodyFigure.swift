import SwiftUI

/// A drawn body with its skeleton, on which joints can be pointed out: standing with the arms
/// well away from it, so that every joint has room for its name.
///
/// The body's left is on the left, as in the table of the analysis. (It has no face: it may as
/// well be seen from behind.) Lengths are in body heights, x from the middle, y from the top.
nonisolated enum BodyFigure {
    static func place(of joint: CocoKeypoint) -> CGPoint {
        guard let pair = JointPair.allCases.first(where: { $0.left == joint || $0.right == joint }) else { return head }
        let right: CGPoint = switch pair {
        case .shoulder: CGPoint(x: 0.115, y: 0.205)
        case .elbow:    CGPoint(x: 0.221, y: 0.311)
        case .wrist:    CGPoint(x: 0.304, y: 0.425)
        case .hip:      CGPoint(x: 0.070, y: 0.510)
        case .knee:     CGPoint(x: 0.096, y: 0.727)
        case .ankle:    CGPoint(x: 0.092, y: 0.930)
        }
        return joint.side == .left ? CGPoint(x: -right.x, y: right.y) : right
    }

    private static let head = CGPoint(x: 0, y: 0.068)
    /// From the tip of one hand to the other.
    static let width = 0.70

    /// The body as one solid shape, `height` high, with its middle at `x`.
    static func outline(height: CGFloat, x: CGFloat, top: CGFloat) -> Path {
        func at(_ dx: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x + dx * height, y: top + y * height) }
        var body = Path()
        func limb(_ a: CGPoint, _ ra: CGFloat, _ b: CGPoint, _ rb: CGFloat) {
            body.addLimb(from: a, radius: ra * height, to: b, radius: rb * height)
        }
        for side: CGFloat in [-1, 1] {
            func joint(_ pair: JointPair) -> CGPoint { let p = place(of: pair.right); return at(side * p.x, p.y) }
            limb(joint(.shoulder), 0.040, joint(.elbow), 0.029)
            limb(joint(.elbow), 0.029, joint(.wrist), 0.018)
            limb(joint(.wrist), 0.020, at(side * 0.335, 0.471), 0.013)
            limb(joint(.hip), 0.056, joint(.knee), 0.037)
            limb(joint(.knee), 0.036, at(side * 0.097, 0.800), 0.037)
            limb(at(side * 0.097, 0.800), 0.037, joint(.ankle), 0.021)
            limb(joint(.ankle), 0.021, at(side * 0.116, 0.972), 0.018)
        }
        // The trunk, down its right side and up its left one: the same way round as the limbs.
        body.move(to: at(0, 0.10))
        body.addLine(to: at(0.030, 0.10))
        body.addCurve(to: at(0.118, 0.166), control1: at(0.030, 0.160), control2: at(0.060, 0.158))
        body.addLine(to: at(0.122, 0.235))
        body.addCurve(to: at(0.080, 0.390), control1: at(0.112, 0.300), control2: at(0.080, 0.330))
        body.addCurve(to: at(0.125, 0.520), control1: at(0.080, 0.440), control2: at(0.122, 0.450))
        body.addLine(to: at(0.030, 0.575))
        body.addQuadCurve(to: at(-0.030, 0.575), control: at(0, 0.560))
        body.addLine(to: at(-0.125, 0.520))
        body.addCurve(to: at(-0.080, 0.390), control1: at(-0.122, 0.450), control2: at(-0.080, 0.440))
        body.addCurve(to: at(-0.122, 0.235), control1: at(-0.080, 0.330), control2: at(-0.112, 0.300))
        body.addLine(to: at(-0.118, 0.166))
        body.addCurve(to: at(-0.030, 0.10), control1: at(-0.060, 0.158), control2: at(-0.030, 0.160))
        body.closeSubpath()
        body.addEllipse(in: CGRect(x: x - 0.049 * height, y: top + 0.004 * height, width: 0.098 * height, height: 0.128 * height))
        return body
    }

    /// The bones, each a line of joints; the ones in the middle belong to neither side.
    static func bones(height: CGFloat, x: CGFloat, top: CGFloat) -> [(side: BodySide, line: Path)] {
        func at(_ p: CGPoint) -> CGPoint { CGPoint(x: x + p.x * height, y: top + p.y * height) }
        func line(_ points: [CGPoint]) -> Path { var path = Path(); path.addLines(points.map(at)); return path }
        let shoulders = CGPoint(x: 0, y: place(of: .leftShoulder).y), hips = CGPoint(x: 0, y: place(of: .leftHip).y)
        var bones: [(side: BodySide, line: Path)] = [
            (.center, line([head, shoulders, hips])),
            (.center, line([place(of: .leftShoulder), place(of: .rightShoulder)])),
            (.center, line([place(of: .leftHip), place(of: .rightHip)])),
        ]
        for side in [BodySide.left, .right] {
            func joints(_ pairs: [JointPair]) -> [CGPoint] { pairs.map { place(of: side == .left ? $0.left : $0.right) } }
            bones.append((side, line(joints([.shoulder, .elbow, .wrist]))))
            bones.append((side, line(joints([.hip, .knee, .ankle]))))
        }
        return bones
    }
}

/// The drawn body in a certain room: where its joints and their names are, and which joint a
/// finger means.
nonisolated struct BodyLayout {
    let height: CGFloat
    let middle: CGFloat
    let top: CGFloat

    /// The ring at a joint, and its name beside it, on the side away from the body.
    static let ring: CGFloat = 27
    static let gap: CGFloat = 4
    static let nameWidth: CGFloat = 26
    /// How far from a joint a finger may be, at most.
    private static let reach: CGFloat = 24

    init(in room: CGSize) {
        // At the sides there has to be room for the names.
        height = min(room.height * 0.94 - 14, (room.width - 90) / BodyFigure.width)
        middle = room.width / 2
        top = (room.height - height) / 2
    }

    func point(_ joint: CocoKeypoint) -> CGPoint {
        let place = BodyFigure.place(of: joint)
        return CGPoint(x: middle + place.x * height, y: top + place.y * height)
    }

    func nameMiddle(of joint: CocoKeypoint) -> CGPoint { beside(joint, by: (Self.ring + Self.nameWidth) / 2 + Self.gap) }

    /// The middle of the ring and the name together.
    func markMiddle(of joint: CocoKeypoint) -> CGPoint { beside(joint, by: (Self.nameWidth + Self.gap) / 2) }

    private func beside(_ joint: CocoKeypoint, by distance: CGFloat) -> CGPoint {
        let point = point(joint)
        return CGPoint(x: point.x + (joint.side == .left ? -distance : distance), y: point.y)
    }

    /// The joint nearest to where the body was touched; its name counts as part of it. On a
    /// small screen the joints are closer together than a finger is wide: fixed areas would
    /// lie over each other, and the one on top would take touches meant for its neighbour.
    func joint(at touch: CGPoint, among pairs: [JointPair]) -> CocoKeypoint? {
        func distance(_ joint: CocoKeypoint) -> CGFloat {
            let from = point(joint), to = nameMiddle(of: joint)
            return hypot(touch.x - touch.x.clamped(to: min(from.x, to.x)...max(from.x, to.x)), touch.y - from.y)
        }
        let nearest = pairs.flatMap { [$0.left, $0.right] }.min { distance($0) < distance($1) }
        return nearest.flatMap { distance($0) <= Self.reach ? $0 : nil }
    }
}
