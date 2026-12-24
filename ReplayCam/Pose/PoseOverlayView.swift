import SwiftUI
import simd

/// The skeleton over the picture it was found in, filling the same frame. If a joint is
/// given, its angles are marked on both sides of the body, with the degrees beside them.
struct PoseOverlayView: View {
    let frame: FrameAnalysis?
    var marked: JointPair?

    var body: some View {
        Canvas { ctx, size in
            guard let frame, let pose = frame.poses.first else { return }
            let points = pose.keypoints.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            // Lines and figures grow with the picture, but not as fast.
            let scale = (min(size.width, size.height) / 260).clamped(to: 0.8...1.8).squareRoot()
            if let marked {
                for kind in [marked.right, marked.left] { drawWedge(of: kind, in: frame, points, scale, ctx) }
            }
            drawSkeleton(pose, points, scale, ctx)
            if let marked {
                drawDegrees(of: marked.right, beside: marked.left, in: frame, points, scale, size, ctx)
                drawDegrees(of: marked.left, beside: marked.right, in: frame, points, scale, size, ctx)
            }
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

    // MARK: - Marked angles

    /// The angle as a filled wedge between its two bones.
    private func drawWedge(of kind: JointAngleKind, in frame: FrameAnalysis, _ points: [CGPoint], _ scale: CGFloat, _ ctx: GraphicsContext) {
        guard frame.angle(kind)?.isValid == true else { return }
        let (a, corner, c) = (points[kind.joints.0.rawValue], points[kind.joints.1.rawValue], points[kind.joints.2.rawValue])
        let start = atan2(a.y - corner.y, a.x - corner.x), end = atan2(c.y - corner.y, c.x - corner.x)
        var sweep = end - start
        if sweep > .pi { sweep -= 2 * .pi }
        if sweep < -.pi { sweep += 2 * .pi }
        let shorterBone = min(hypot(a.x - corner.x, a.y - corner.y), hypot(c.x - corner.x, c.y - corner.y))
        var wedge = Path()
        wedge.move(to: corner)
        wedge.addArc(center: corner, radius: min(shorterBone * 0.4, 34 * scale), startAngle: .radians(start),
                     endAngle: .radians(start + sweep), clockwise: sweep < 0)
        wedge.closeSubpath()
        ctx.fill(wedge, with: .color(kind.joints.1.side.color.opacity(0.45)))
    }

    /// The figure stands beside its joint, on the side away from the same joint on the
    /// other half of the body. So the two never cover each other, nor the face.
    private func drawDegrees(of kind: JointAngleKind, beside other: JointAngleKind, in frame: FrameAnalysis,
                             _ points: [CGPoint], _ scale: CGFloat, _ picture: CGSize, _ ctx: GraphicsContext) {
        guard let angle = frame.angle(kind), angle.isValid else { return }
        let joint = points[kind.joints.1.rawValue], partner = points[other.joints.1.rawValue]
        // One exactly behind the other: the left one to the right, as when facing the camera.
        let isRightmost = joint.x == partner.x ? kind.joints.1.side == .left : joint.x > partner.x
        let text = ctx.resolve(Text(AngleText.degrees(angle.degrees)).font(.timeFigures(15 * scale)).foregroundStyle(kind.joints.1.side.color))
        let size = text.measure(in: CGSize(width: 200, height: 100))
        let half = size.width / 2 + 5
        let centre = CGPoint(x: (joint.x + (isRightmost ? 1 : -1) * (half + 9 * scale)).clamped(to: half...max(half, picture.width - half)),
                             y: joint.y)
        let plate = CGRect(x: centre.x - half, y: centre.y - size.height / 2 - 1, width: 2 * half, height: size.height + 2)
        ctx.fill(Path(roundedRect: plate, cornerRadius: 6), with: .color(.black.opacity(0.65)))
        ctx.draw(text, at: centre)
    }
}

/// How angles are written.
nonisolated enum AngleText {
    static func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }
    /// A joint that was not recognised in this frame.
    static let unknown = "—"
}
