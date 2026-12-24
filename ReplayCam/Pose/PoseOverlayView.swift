import SwiftUI
import simd

/// The skeleton over the picture it was found in, filling the same frame. Joints can be marked
/// with what was measured there: the angle or the speed, with the figure beside it.
struct PoseOverlayView: View {
    struct Mark {
        let reading: Reading
        let value: Double
    }

    let frame: FrameAnalysis?
    var marks: [Mark] = []

    var body: some View {
        Canvas { ctx, size in
            guard let frame, let pose = frame.poses.first else { return }
            let points = pose.keypoints.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            // Lines and figures grow with the picture, but not as fast.
            let scale = (min(size.width, size.height) / 260).clamped(to: 0.8...1.8).squareRoot()
            for mark in marks { drawWedge(of: mark, points, scale, ctx) }
            drawSkeleton(pose, points, scale, ctx)
            for mark in marks { drawFigure(of: mark, points, scale, size, ctx) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Skeleton

    private func drawSkeleton(_ pose: PoseResult, _ points: [CGPoint], _ scale: CGFloat, _ ctx: GraphicsContext) {
        let nearness = nearness(in: pose)

        for (a, b) in Skeleton.edges {
            let ka = pose.keypoints[a.rawValue], kb = pose.keypoints[b.rawValue]
            guard ka.confidence >= Skeleton.minimumConfidence, kb.confidence >= Skeleton.minimumConfidence else { continue }
            let near = nearness(ka).flatMap { na in nearness(kb).map { (na + $0) / 2 } }
            var bone = Path()
            bone.move(to: points[a.rawValue])
            bone.addLine(to: points[b.rawValue])
            ctx.stroke(bone, with: .color(Skeleton.side(of: a, b).color.opacity(near.map { 0.5 + $0 * 0.5 } ?? 1)),
                       style: StrokeStyle(lineWidth: (near.map { 1.5 + $0 * 2.5 } ?? 2.5) * scale, lineCap: .round))
        }

        for (joint, point) in zip(pose.keypoints, points) where joint.confidence >= Skeleton.minimumConfidence {
            let near = nearness(joint)
            let radius = (near.map { 2 + $0 * 2.5 } ?? 3) * scale, opacity = near.map { 0.55 + $0 * 0.45 } ?? 1
            let dot = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
            ctx.fill(Path(ellipseIn: dot), with: .color(.white.opacity(opacity)))
            ctx.stroke(Path(ellipseIn: dot.insetBy(dx: -0.5, dy: -0.5)), with: .color(.black.opacity(opacity * 0.4)), lineWidth: 1)
        }
    }

    /// How near to the camera a joint is, compared with the others: 0 farthest, 1 nearest.
    /// Nil without 3D positions. Near parts are drawn thicker and more solid.
    private func nearness(in pose: PoseResult) -> (Keypoint) -> CGFloat? {
        let depths = pose.keypoints.compactMap(\.worldPos?.z)
        guard let far = depths.min(), let near = depths.max() else { return { _ in nil } }
        return { joint in
            guard let z = joint.worldPos?.z else { return nil }
            return near - far > 0.01 ? CGFloat((z - far) / (near - far)) : 0.5
        }
    }

    // MARK: - Marks

    /// The angle as a filled wedge between its two bones.
    private func drawWedge(of mark: Mark, _ points: [CGPoint], _ scale: CGFloat, _ ctx: GraphicsContext) {
        guard mark.reading.measure == .angle, let kind = JointAngleKind(at: mark.reading.joint) else { return }
        let wedge = Path(angleAt: points[kind.joints.1.rawValue], between: points[kind.joints.0.rawValue],
                         and: points[kind.joints.2.rawValue], radius: 34 * scale)
        ctx.fill(wedge, with: .color(mark.reading.joint.side.color.opacity(0.45)))
    }

    /// The figure stands beside its joint, on the side away from the same joint on the
    /// other half of the body. So the two never cover each other, nor the face. Where the edge
    /// of the picture leaves too little room, it moves up, off the joint (down at the upper edge).
    private func drawFigure(of mark: Mark, _ points: [CGPoint], _ scale: CGFloat, _ picture: CGSize, _ ctx: GraphicsContext) {
        let side = mark.reading.joint.side
        guard let pair = JointPair.allCases.first(where: { $0.left == mark.reading.joint || $0.right == mark.reading.joint }) else { return }
        let joint = points[mark.reading.joint.rawValue], partner = points[(side == .left ? pair.right : pair.left).rawValue]
        // One exactly behind the other: the left one to the right, as when facing the camera.
        let isRightmost = joint.x == partner.x ? side == .left : joint.x > partner.x
        let words = [mark.reading.measure.figure(mark.value), mark.reading.measure.unit].compactMap { $0 }.joined(separator: " ")
        let text = ctx.resolve(Text(words).font(.timeFigures(15 * scale)).foregroundStyle(side.color))
        let size = text.measure(in: CGSize(width: 200, height: 100)), gap = 9 * scale
        let plate = CGRect(x: -size.width / 2 - 5, y: -size.height / 2 - 1, width: size.width + 10, height: size.height + 2)
        let beside = joint.x + (isRightmost ? 1 : -1) * (plate.width / 2 + gap)
        let x = beside.clamped(to: plate.width / 2...max(plate.width / 2, picture.width - plate.width / 2))
        let offTheJoint = min(1, abs(x - beside) / gap) * (plate.height / 2 + gap)
        let y = joint.y + (joint.y < plate.height + gap ? offTheJoint : -offTheJoint)
        ctx.fill(Path(roundedRect: plate.offsetBy(dx: x, dy: y), cornerRadius: 6), with: .color(.black.opacity(0.65)))
        ctx.draw(text, at: CGPoint(x: x, y: y))
    }
}

nonisolated extension Path {
    /// The angle at `corner` as a wedge between two bones, which it never reaches the end of.
    init(angleAt corner: CGPoint, between a: CGPoint, and c: CGPoint, radius: CGFloat) {
        let start = atan2(a.y - corner.y, a.x - corner.x), end = atan2(c.y - corner.y, c.x - corner.x)
        var sweep = end - start
        if sweep > .pi { sweep -= 2 * .pi }
        if sweep < -.pi { sweep += 2 * .pi }
        let shorterBone = min(hypot(a.x - corner.x, a.y - corner.y), hypot(c.x - corner.x, c.y - corner.y))
        self.init()
        move(to: corner)
        addArc(center: corner, radius: min(shorterBone * 0.4, radius), startAngle: .radians(start),
               endAngle: .radians(start + sweep), clockwise: sweep < 0)
        closeSubpath()
    }
}
