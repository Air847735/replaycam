import CoreGraphics
import simd

// The data the pose module passes around: what was detected in a frame.
// No detector, no drawing, no UI.

/// One body joint found in a frame.
nonisolated struct Keypoint {
    let x: CGFloat          // normalized 0–1, origin top-left (for display)
    let y: CGFloat
    let confidence: Float
    /// 3D position in metres, when the detector provides one: x to the right of the
    /// picture, y up, z towards the camera (larger = nearer). Only differences
    /// between joints mean anything — where the origin is depends on the detector.
    var worldPos: SIMD3<Float>? = nil
}

/// One person found in a frame.
nonisolated struct PoseResult {
    let boundingBox: CGRect   // normalized 0–1, origin top-left
    let confidence: Float
    let keypoints: [Keypoint] // indexed by CocoKeypoint.rawValue
}

/// Everything known about one analysed frame of a clip.
nonisolated struct FrameAnalysis {
    /// The moment of the video that was looked at.
    let time: Double
    /// When the picture seen at that moment began: `time` or a little earlier. From one
    /// analysed picture to the next this is not always the same step, which speeds have to
    /// be measured with.
    let pictureTime: Double
    let poses: [PoseResult]
    let angles: [JointAngle]
    let imageSize: CGSize

    init(time: Double, pictureTime: Double? = nil, poses: [PoseResult], angles: [JointAngle], imageSize: CGSize) {
        self.time = time
        self.pictureTime = pictureTime ?? time
        self.poses = poses
        self.angles = angles
        self.imageSize = imageSize
    }
}

/// The body joints, in COCO-17 order. `rawValue` is the index into `PoseResult.keypoints`.
nonisolated enum CocoKeypoint: Int, CaseIterable {
    case nose, leftEye, rightEye, leftEar, rightEar
    case leftShoulder, rightShoulder
    case leftElbow, rightElbow
    case leftWrist, rightWrist
    case leftHip, rightHip
    case leftKnee, rightKnee
    case leftAnkle, rightAnkle
}

/// Which side of the body something is on. Decides the colour of a bone.
nonisolated enum BodySide: Equatable {
    case left, right, center
}

nonisolated extension CocoKeypoint {
    var side: BodySide {
        switch self {
        case .leftEye, .leftEar, .leftShoulder, .leftElbow, .leftWrist, .leftHip, .leftKnee, .leftAnkle:
            return .left
        case .rightEye, .rightEar, .rightShoulder, .rightElbow, .rightWrist, .rightHip, .rightKnee, .rightAnkle:
            return .right
        case .nose:
            return .center
        }
    }
}

/// The same joint on both sides of the body, from the top of the body to the bottom.
///
/// The raw values are part of the user's saved settings (see `ReadingChoice`): do not rename them.
nonisolated enum JointPair: String, CaseIterable, Identifiable {
    case shoulder, elbow, wrist, hip, knee, ankle

    var id: Self { self }

    var name: String {
        switch self {
        case .shoulder: return "肩膀"
        case .elbow:    return "手肘"
        case .wrist:    return "手腕"
        case .hip:      return "髖部"
        case .knee:     return "膝蓋"
        case .ankle:    return "腳踝"
        }
    }

    /// The person's own left and right.
    var left: CocoKeypoint {
        switch self {
        case .shoulder: return .leftShoulder
        case .elbow:    return .leftElbow
        case .wrist:    return .leftWrist
        case .hip:      return .leftHip
        case .knee:     return .leftKnee
        case .ankle:    return .leftAnkle
        }
    }

    var right: CocoKeypoint {
        switch self {
        case .shoulder: return .rightShoulder
        case .elbow:    return .rightElbow
        case .wrist:    return .rightWrist
        case .hip:      return .rightHip
        case .knee:     return .rightKnee
        case .ankle:    return .rightAnkle
        }
    }
}

/// How the skeleton is drawn, shared by the on-screen overlay and the exported video.
nonisolated enum Skeleton {
    /// The bones: pairs of joints joined by a line.
    static let edges: [(CocoKeypoint, CocoKeypoint)] = [
        (.nose,          .leftEye),    (.nose,         .rightEye),
        (.leftEye,       .leftEar),    (.rightEye,     .rightEar),
        (.leftShoulder,  .rightShoulder),
        (.leftShoulder,  .leftElbow),  (.rightShoulder, .rightElbow),
        (.leftElbow,     .leftWrist),  (.rightElbow,    .rightWrist),
        (.leftShoulder,  .leftHip),    (.rightShoulder, .rightHip),
        (.leftHip,       .rightHip),
        (.leftHip,       .leftKnee),   (.rightHip,      .rightKnee),
        (.leftKnee,      .leftAnkle),  (.rightKnee,     .rightAnkle),
    ]

    /// Joints less certain than this are not drawn, nor are bones ending in one.
    static let minimumConfidence: Float = 0.25

    /// The side a bone is coloured as: left if either end is a left joint,
    /// otherwise right if either end is a right joint, otherwise centre.
    static func side(of a: CocoKeypoint, _ b: CocoKeypoint) -> BodySide {
        if a.side == .left  || b.side == .left  { return .left }
        if a.side == .right || b.side == .right { return .right }
        return .center
    }
}
