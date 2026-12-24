import CoreGraphics
import Foundation
import MediaPipeTasksVision
import simd

// MARK: - Detector

/// Finds the person in a picture, using MediaPipe's Pose Landmarker.
///
/// Every picture is looked at on its own (MediaPipe's "image" mode). The analysis
/// only samples 10 pictures per second, and between two samples a fast-moving
/// athlete can travel further than MediaPipe's frame-to-frame tracking ("video"
/// mode) expects — so tracking is deliberately not used.
///
/// A detector must not be used from two threads at once: keep it inside one actor
/// or queue (`VideoAnalyzer` owns one).
nonisolated final class PoseDetector {

    /// The model file bundled with the app (`<modelName>.task`).
    static let modelName = "pose_landmarker_full"

    static var bundledModelPath: String? {
        Bundle.main.path(forResource: modelName, ofType: "task")
    }

    private let landmarker: PoseLandmarker?

    /// Loads the model (about 0.1 s — do not call on the main thread).
    /// `modelPath` is only passed by the tests, which have no app bundle.
    init(modelPath: String? = PoseDetector.bundledModelPath) {
        guard let modelPath else {
            print("⚠️ 骨架模型：App 裡找不到 \(Self.modelName).task")
            landmarker = nil
            return
        }
        // MediaPipe reports usage to Google every time a model has been used. Make
        // sure that report cannot leave the phone before MediaPipe gets to run. (The
        // app already does this when it starts; the tests come in here directly.)
        OfflineGuard.install()
        var options = PoseLandmarkerOptions()
        options.baseOptions.modelAssetPath = modelPath
        options.runningMode = .image
        options.numPoses = 1          // the app analyses one person per clip
        do {
            landmarker = try PoseLandmarker(options: options)
        } catch {
            print("⚠️ 骨架模型：載入失敗（\(error.localizedDescription)）")
            landmarker = nil
        }
    }

    /// False when the model could not be loaded; `detect` then finds nobody.
    var isReady: Bool { landmarker != nil }

    /// The people found in an upright picture — at most one, or none.
    func detect(in image: CGImage) -> [PoseResult] {
        guard let landmarker else { return [] }
        do {
            let result = try landmarker.detect(image: MPImage(cgImage: image))
            return PoseLandmarkMap.poses(from: result)
        } catch {
            print("⚠️ 骨架模型：這張畫面分析失敗（\(error.localizedDescription)）")
            return []
        }
    }
}

// MARK: - MediaPipe's answer → the app's pose data

/// Turns what MediaPipe reports (33 landmarks per person) into the app's own
/// `PoseResult`. Arithmetic only — no model is needed to test it.
nonisolated enum PoseLandmarkMap {

    /// How many landmarks MediaPipe reports for one person.
    static let landmarkCount = 33

    /// Where each joint the app uses sits in MediaPipe's list. The eyes and ears
    /// are left out on purpose: the skeleton has always been drawn without them.
    static let landmarkIndex: [(joint: CocoKeypoint, landmark: Int)] = [
        (.nose, 0),
        (.leftShoulder, 11), (.rightShoulder, 12),
        (.leftElbow, 13),    (.rightElbow, 14),
        (.leftWrist, 15),    (.rightWrist, 16),
        (.leftHip, 23),      (.rightHip, 24),
        (.leftKnee, 25),     (.rightKnee, 26),
        (.leftAnkle, 27),    (.rightAnkle, 28),
    ]

    /// A joint no more certain than this counts as not found at all.
    static let minimumConfidence: Float = 0.1

    /// Every person in a MediaPipe result.
    static func poses(from result: PoseLandmarkerResult) -> [PoseResult] {
        result.landmarks.enumerated().compactMap { index, landmarks in
            let world = index < result.worldLandmarks.count ? result.worldLandmarks[index] : []
            return pose(landmarks: landmarks, world: world)
        }
    }

    /// One person. `landmarks` are positions in the picture (0–1, origin top-left —
    /// the same convention as `Keypoint`); `world` are the matching 3D positions.
    /// Returns nil when the list is not a full pose or no joint is certain enough.
    static func pose(landmarks: [NormalizedLandmark], world: [Landmark]) -> PoseResult? {
        guard landmarks.count >= landmarkCount else { return nil }
        let hasWorld = world.count >= landmarkCount

        var keypoints = Array(repeating: Keypoint(x: 0, y: 0, confidence: 0),
                              count: CocoKeypoint.allCases.count)
        for (joint, index) in landmarkIndex {
            let landmark = landmarks[index]
            let certainty = confidence(visibility: landmark.visibility, presence: landmark.presence)
            guard certainty > minimumConfidence else { continue }
            keypoints[joint.rawValue] = Keypoint(
                x: CGFloat(landmark.x), y: CGFloat(landmark.y),
                confidence: certainty,
                worldPos: hasWorld ? worldPosition(world[index]) : nil)
        }

        let found = keypoints.filter { $0.confidence > minimumConfidence }
        guard !found.isEmpty else { return nil }
        let xs = found.map(\.x), ys = found.map(\.y)
        return PoseResult(
            boundingBox: CGRect(x: xs.min()!, y: ys.min()!,
                                width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!),
            // MediaPipe gives no score for the person as a whole: use the joints' average.
            confidence: found.map(\.confidence).reduce(0, +) / Float(found.count),
            keypoints: keypoints)
    }

    /// How sure the model is about one joint, 0–1: the lower of "not hidden"
    /// (visibility) and "inside the picture" (presence). A value the model does
    /// not report counts as certain.
    static func confidence(visibility: Float?, presence: Float?) -> Float {
        max(0, min(1, min(visibility ?? 1, presence ?? 1)))
    }

    /// MediaPipe measures 3D positions in metres from the middle of the hips, with
    /// y pointing down and z pointing away from the camera. The app keeps y up and
    /// z towards the camera (larger = nearer), as it always has.
    static func worldPosition(_ landmark: Landmark) -> SIMD3<Float> {
        SIMD3<Float>(landmark.x, -landmark.y, -landmark.z)
    }
}
