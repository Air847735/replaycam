import Foundation
import simd

/// One measured joint angle in one frame.
nonisolated struct JointAngle {
    let kind: JointAngleKind
    let degrees: Double
    let isValid: Bool

    var name: String { kind.name }
}

/// The joint angles the app measures, in the order they are shown.
nonisolated enum JointAngleKind: CaseIterable {
    case leftElbow, rightElbow
    case leftKnee, rightKnee
    case leftHip, rightHip
    case leftShoulder, rightShoulder

    /// Name shown on the cards and charts.
    var name: String {
        switch self {
        case .leftElbow:     return "左肘"
        case .rightElbow:    return "右肘"
        case .leftKnee:      return "左膝"
        case .rightKnee:     return "右膝"
        case .leftHip:       return "左髖"
        case .rightHip:      return "右髖"
        case .leftShoulder:  return "左肩"
        case .rightShoulder: return "右肩"
        }
    }

    /// The three joints that define the angle. The middle one is the vertex.
    var joints: (CocoKeypoint, CocoKeypoint, CocoKeypoint) {
        switch self {
        case .leftElbow:     return (.leftShoulder,  .leftElbow,     .leftWrist)
        case .rightElbow:    return (.rightShoulder, .rightElbow,    .rightWrist)
        case .leftKnee:      return (.leftHip,       .leftKnee,      .leftAnkle)
        case .rightKnee:     return (.rightHip,      .rightKnee,     .rightAnkle)
        case .leftHip:       return (.leftShoulder,  .leftHip,       .leftKnee)
        case .rightHip:      return (.rightShoulder, .rightHip,      .rightKnee)
        case .leftShoulder:  return (.leftElbow,     .leftShoulder,  .leftHip)
        case .rightShoulder: return (.rightElbow,    .rightShoulder, .rightHip)
        }
    }
}

/// The same joint on both sides of the body: one row of the angle table, one chart.
nonisolated enum JointPair: CaseIterable, Identifiable {
    case elbow, knee, hip, shoulder

    var id: Self { self }

    var name: String {
        switch self {
        case .elbow:    return "手肘"
        case .knee:     return "膝蓋"
        case .hip:      return "髖部"
        case .shoulder: return "肩膀"
        }
    }

    /// The runner's own left and right.
    var left: JointAngleKind {
        switch self {
        case .elbow:    return .leftElbow
        case .knee:     return .leftKnee
        case .hip:      return .leftHip
        case .shoulder: return .leftShoulder
        }
    }

    var right: JointAngleKind {
        switch self {
        case .elbow:    return .rightElbow
        case .knee:     return .rightKnee
        case .hip:      return .rightHip
        case .shoulder: return .rightShoulder
        }
    }
}

/// Joint-angle arithmetic. No detector, no UI.
nonisolated enum JointAngles {
    /// An angle only counts when all three of its joints are more certain than this.
    static let minimumConfidence: Float = 0.3

    /// Every joint angle of a pose, in display order. An angle whose joints are
    /// not certain enough is returned with `isValid == false` and 0 degrees.
    static func compute(for pose: PoseResult) -> [JointAngle] {
        let kps = pose.keypoints
        return JointAngleKind.allCases.map { kind in
            let (a, b, c) = kind.joints
            let ka = kps[a.rawValue], kb = kps[b.rawValue], kc = kps[c.rawValue]
            let valid = ka.confidence > minimumConfidence
                     && kb.confidence > minimumConfidence
                     && kc.confidence > minimumConfidence
            return JointAngle(kind: kind, degrees: valid ? degrees(ka, kb, kc) : 0, isValid: valid)
        }
    }

    /// The angle at `b` between the directions towards `a` and `c`, 0…180 degrees.
    /// Uses the 3D positions when all three joints have one (not affected by the
    /// viewing angle); otherwise the positions in the picture.
    static func degrees(_ a: Keypoint, _ b: Keypoint, _ c: Keypoint) -> Double {
        if let wa = a.worldPos, let wb = b.worldPos, let wc = c.worldPos {
            let v1 = wa - wb
            let v2 = wc - wb
            let mag = simd_length(v1) * simd_length(v2)
            guard mag > 0 else { return 0 }
            let cosA = (simd_dot(v1, v2) / mag).clamped(to: -1...1)
            return acos(Double(cosA)) * 180 / .pi
        }
        // 2D fallback
        let v1x = a.x - b.x, v1y = a.y - b.y
        let v2x = c.x - b.x, v2y = c.y - b.y
        let dot  = v1x * v2x + v1y * v2y
        let mag1 = sqrt(v1x * v1x + v1y * v1y)
        let mag2 = sqrt(v2x * v2x + v2y * v2y)
        guard mag1 > 0, mag2 > 0 else { return 0 }
        let cosA = max(-1, min(1, Double(dot / (mag1 * mag2))))
        return acos(cosA) * 180 / .pi
    }
}
