import AVFoundation
import Combine
import CoreGraphics
import Foundation
import MediaPipeTasksVision
import UIKit
import simd

// MARK: - A person drawn in code

/// A simple person made of shapes — not a photo. MediaPipe recognises it, so the
/// tests can run the real model without keeping a picture of anyone in the
/// repository, and they know exactly where every joint was drawn.
struct DrawnFigure {
    /// Where each joint was drawn, in the picture's 0–1 coordinates (origin top-left).
    var joints: [CocoKeypoint: CGPoint]

    /// Standing, facing the camera, arms hanging a little away from the body.
    /// The figure's own left is on the right of the picture, as with a real person.
    /// `top` and `height` are fractions of the picture's height.
    static func standing(centreX: CGFloat, top: CGFloat, height: CGFloat, pictureSize: CGSize) -> DrawnFigure {
        let widthPerHeight = height * pictureSize.height / pictureSize.width
        func at(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
            CGPoint(x: centreX + dx * widthPerHeight, y: top + dy * height)
        }
        return DrawnFigure(joints: [
            .nose: at(0, 0.07),
            .leftShoulder: at(0.11, 0.19),  .rightShoulder: at(-0.11, 0.19),
            .leftElbow: at(0.17, 0.35),     .rightElbow: at(-0.17, 0.35),
            .leftWrist: at(0.20, 0.50),     .rightWrist: at(-0.20, 0.50),
            .leftHip: at(0.065, 0.52),      .rightHip: at(-0.065, 0.52),
            .leftKnee: at(0.075, 0.74),     .rightKnee: at(-0.075, 0.74),
            .leftAnkle: at(0.08, 0.95),     .rightAnkle: at(-0.08, 0.95),
        ])
    }

    /// The figure in front of a wall and a floor.
    func image(size: CGSize) -> CGImage {
        let w = Int(size.width), h = Int(size.height)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)     // origin top-left
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: 1) }
        func px(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
        func j(_ k: CocoKeypoint) -> CGPoint { px(joints[k]!) }
        func line(_ a: CGPoint, _ b: CGPoint, _ color: CGColor, _ width: CGFloat) {
            ctx.setStrokeColor(color); ctx.setLineWidth(width); ctx.setLineCap(.round)
            ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath()
        }
        func oval(_ centre: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ color: CGColor) {
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(x: centre.x - rx, y: centre.y - ry, width: rx * 2, height: ry * 2))
        }
        let skin = rgb(0.87, 0.68, 0.55), shirt = rgb(0.15, 0.35, 0.70), trousers = rgb(0.12, 0.12, 0.16)
        let unit = abs(j(.leftShoulder).x - j(.rightShoulder).x)            // shoulder width in pixels

        ctx.setFillColor(rgb(0.80, 0.82, 0.84)); ctx.fill(CGRect(origin: .zero, size: size))
        ctx.setFillColor(rgb(0.55, 0.50, 0.45))
        ctx.fill(CGRect(x: 0, y: size.height * 0.86, width: size.width, height: size.height * 0.14))

        // Legs and shoes
        for (hip, knee, ankle) in [(CocoKeypoint.leftHip, CocoKeypoint.leftKnee, CocoKeypoint.leftAnkle),
                                   (.rightHip, .rightKnee, .rightAnkle)] {
            line(j(hip), j(knee), trousers, unit * 0.42)
            line(j(knee), j(ankle), trousers, unit * 0.34)
            oval(CGPoint(x: j(ankle).x, y: j(ankle).y + unit * 0.08), unit * 0.28, unit * 0.13, rgb(0.9, 0.9, 0.9))
        }
        // Body
        ctx.setFillColor(shirt)
        ctx.beginPath(); ctx.move(to: j(.leftShoulder)); ctx.addLine(to: j(.rightShoulder))
        ctx.addLine(to: j(.rightHip)); ctx.addLine(to: j(.leftHip)); ctx.closePath(); ctx.fillPath()
        line(j(.leftShoulder), j(.rightShoulder), shirt, unit * 0.36)
        line(j(.leftHip), j(.rightHip), trousers, unit * 0.40)
        // Arms: sleeve, forearm, hand
        for (shoulder, elbow, wrist) in [(CocoKeypoint.leftShoulder, CocoKeypoint.leftElbow, CocoKeypoint.leftWrist),
                                         (.rightShoulder, .rightElbow, .rightWrist)] {
            line(j(shoulder), j(elbow), shirt, unit * 0.30)
            line(j(elbow), j(wrist), skin, unit * 0.24)
            oval(j(wrist), unit * 0.17, unit * 0.17, skin)
        }
        // Neck and head, with a simple face
        let head = j(.nose), r = unit * 0.36
        let neck = CGPoint(x: head.x, y: j(.leftShoulder).y - unit * 0.13)
        line(neck, head, skin, unit * 0.26)
        ctx.setFillColor(skin)
        ctx.fillEllipse(in: CGRect(x: head.x - r * 0.85, y: head.y - r, width: r * 1.7, height: r * 2.1))
        ctx.saveGState()
        ctx.clip(to: CGRect(x: head.x - r, y: head.y - r * 1.1, width: r * 2, height: r * 0.75))
        oval(CGPoint(x: head.x, y: head.y - r * 0.23), r * 0.9, r * 0.85, rgb(0.15, 0.10, 0.08))   // hair
        ctx.restoreGState()
        for side: CGFloat in [-1, 1] {
            oval(CGPoint(x: head.x + side * r * 0.36, y: head.y - r * 0.02), r * 0.16, r * 0.10, rgb(1, 1, 1))
            oval(CGPoint(x: head.x + side * r * 0.36, y: head.y - r * 0.02), r * 0.07, r * 0.08, rgb(0.1, 0.1, 0.1))
            line(CGPoint(x: head.x + side * r * 0.2, y: head.y - r * 0.24),
                 CGPoint(x: head.x + side * r * 0.52, y: head.y - r * 0.26), rgb(0.2, 0.12, 0.1), r * 0.07)
        }
        line(CGPoint(x: head.x, y: head.y + r * 0.05), CGPoint(x: head.x, y: head.y + r * 0.38), rgb(0.72, 0.52, 0.42), r * 0.1)
        line(CGPoint(x: head.x - r * 0.28, y: head.y + r * 0.66), CGPoint(x: head.x + r * 0.28, y: head.y + r * 0.66),
             rgb(0.6, 0.25, 0.25), r * 0.1)
        return ctx.makeImage()!
    }

    /// The joint the detector placed furthest from where it was drawn, and how far
    /// (as a fraction of the picture's size).
    func worstMiss(of pose: PoseResult) -> (joint: CocoKeypoint, distance: CGFloat) {
        var worst: (CocoKeypoint, CGFloat) = (.nose, 0)
        for (joint, drawn) in joints {
            let found = pose.keypoints[joint.rawValue]
            let miss = found.confidence > 0 ? max(abs(found.x - drawn.x), abs(found.y - drawn.y)) : 1
            if miss > worst.1 { worst = (joint, miss) }
        }
        return worst
    }
}

/// A plain grey picture with nobody in it.
func emptyPicture(size: CGSize) -> CGImage {
    let w = Int(size.width), h = Int(size.height)
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.setFillColor(CGColor(red: 0.4, green: 0.4, blue: 0.4, alpha: 1))
    ctx.fill(CGRect(origin: .zero, size: size))
    return ctx.makeImage()!
}

/// The joints the app uses (everything except the eyes and ears).
private let usedJoints: [CocoKeypoint] = PoseLandmarkMap.landmarkIndex.map(\.joint)

// MARK: - MediaPipe's answer → the app's pose data (no model involved)

func testPoseLandmarkMap() {
    print("\n— 骨架：MediaPipe 的結果轉成 App 的資料 —")
    // Landmark number i sits at x = i/100, y = 0.5 + i/200; in 3D at (i/100, i/50, 3i/100) metres.
    func landmarks(_ change: (Int) -> (Float?, Float?) = { _ in (0.9, 0.8) }) -> [NormalizedLandmark] {
        (0..<33).map { i in
            NormalizedLandmark(x: Float(i) / 100, y: 0.5 + Float(i) / 200, z: 0, visibility: change(i).0, presence: change(i).1)
        }
    }
    let world = (0..<33).map { Landmark(x: Float($0) / 100, y: Float($0) / 50, z: Float($0) * 0.03) }

    guard let pose = PoseLandmarkMap.pose(landmarks: landmarks(), world: world) else {
        check(false, "33 個關節點轉得出一個人"); return
    }
    let expected: [(CocoKeypoint, Int)] = [
        (.nose, 0), (.leftShoulder, 11), (.rightShoulder, 12), (.leftElbow, 13), (.rightElbow, 14),
        (.leftWrist, 15), (.rightWrist, 16), (.leftHip, 23), (.rightHip, 24),
        (.leftKnee, 25), (.rightKnee, 26), (.leftAnkle, 27), (.rightAnkle, 28)]
    check(pose.keypoints.count == 17, "一個人固定 17 格關節資料")
    check(expected.allSatisfy { abs(pose.keypoints[$0.0.rawValue].x - CGFloat($0.1) / 100) < 1e-6 },
          "每個關節取自 MediaPipe 清單裡正確的位置（鼻 0、肩 11/12、肘 13/14、腕 15/16、髖 23/24、膝 25/26、踝 27/28）")
    check(expected.allSatisfy { abs(pose.keypoints[$0.0.rawValue].y - (0.5 + CGFloat($0.1) / 200)) < 1e-6 },
          "畫面位置原樣使用（左上角為原點，y 不用翻轉）")
    check([CocoKeypoint.leftEye, .rightEye, .leftEar, .rightEar].allSatisfy { pose.keypoints[$0.rawValue].confidence == 0 },
          "眼睛與耳朵不使用（骨架維持原本的 13 個關節）")
    check(expected.allSatisfy { abs(pose.keypoints[$0.0.rawValue].confidence - 0.8) < 1e-6 },
          "信心值取「沒被擋住」與「在畫面內」兩者較低的那個")
    check(abs(PoseLandmarkMap.confidence(visibility: 0.3, presence: 0.9) - 0.3) < 1e-6
          && abs(PoseLandmarkMap.confidence(visibility: nil, presence: 0.6) - 0.6) < 1e-6
          && abs(PoseLandmarkMap.confidence(visibility: 0.7, presence: nil) - 0.7) < 1e-6
          && PoseLandmarkMap.confidence(visibility: nil, presence: nil) == 1,
          "模型沒回報的那一項不拖低信心值")
    check(PoseLandmarkMap.confidence(visibility: 1.4, presence: 2) == 1 && PoseLandmarkMap.confidence(visibility: -0.2, presence: 1) == 0,
          "信心值限制在 0 到 1 之間")

    // Joints the model is not sure about
    let unsure = PoseLandmarkMap.pose(landmarks: landmarks { $0 == 13 ? (0.1, 1) : ($0 == 14 ? (0.11, 1) : (0.9, 0.8)) }, world: world)
    let elbowL = unsure?.keypoints[CocoKeypoint.leftElbow.rawValue], elbowR = unsure?.keypoints[CocoKeypoint.rightElbow.rawValue]
    check(elbowL?.confidence == 0 && elbowL?.x == 0 && elbowL?.worldPos == nil, "信心值不高於 0.1 的關節當作沒找到")
    check(abs((elbowR?.confidence ?? 0) - 0.11) < 1e-6 && abs((elbowR?.x ?? 0) - 0.14) < 1e-6, "高於 0.1 就保留，由畫面與角度各自的門檻決定用不用")

    // 3D positions
    let shoulder = pose.keypoints[CocoKeypoint.leftShoulder.rawValue].worldPos     // landmark 11
    check(shoulder.map { abs($0.x - 0.11) < 1e-6 && abs($0.y + 0.22) < 1e-6 && abs($0.z + 0.33) < 1e-6 } == true,
          "3D 位置：x 不變，y 與 z 反向（App 的慣例是 y 向上、z 朝鏡頭）")
    // Uneven positions so the angle is not trivially 180°
    let bent = [Landmark(x: 0.1, y: -0.4, z: 0.05), Landmark(x: 0.0, y: 0.0, z: 0.0), Landmark(x: 0.3, y: 0.1, z: -0.2)]
    let rawAngle: Double = {
        let v1 = SIMD3(bent[0].x, bent[0].y, bent[0].z) - SIMD3(bent[1].x, bent[1].y, bent[1].z)
        let v2 = SIMD3(bent[2].x, bent[2].y, bent[2].z) - SIMD3(bent[1].x, bent[1].y, bent[1].z)
        return Double(acos(simd_dot(v1, v2) / (simd_length(v1) * simd_length(v2)))) * 180 / .pi
    }()
    let converted = bent.map { Keypoint(x: 0, y: 0, confidence: 1, worldPos: PoseLandmarkMap.worldPosition($0)) }
    check(abs(JointAngles.degrees(converted[0], converted[1], converted[2]) - rawAngle) < 1e-3 && rawAngle > 60 && rawAngle < 150,
          "座標方向的轉換不改變關節角度（\(String(format: "%.1f", rawAngle))°）")
    let flat = PoseLandmarkMap.pose(landmarks: landmarks(), world: [])
    check(flat != nil && flat!.keypoints.allSatisfy { $0.worldPos == nil }, "模型沒給 3D 位置時留空（角度會改用畫面位置計算）")

    // Not a person
    check(PoseLandmarkMap.pose(landmarks: Array(landmarks().prefix(32)), world: world) == nil, "關節點不足 33 個時不當成一個人")
    check(PoseLandmarkMap.pose(landmarks: landmarks { _ in (0.05, 1) }, world: world) == nil, "每個關節都不確定時不當成一個人")

    // The summary values
    check(abs(pose.boundingBox.minX) < 1e-6 && abs(pose.boundingBox.width - 0.28) < 1e-6
          && abs(pose.boundingBox.minY - 0.5) < 1e-6 && abs(pose.boundingBox.height - 0.14) < 1e-6,
          "人的範圍框住所有找到的關節")
    check(abs(pose.confidence - 0.8) < 1e-5, "整個人的信心值是各關節的平均")

    // A whole MediaPipe result
    let two = PoseLandmarkerResult(landmarks: [landmarks(), landmarks { _ in (0.5, 0.5) }],
                                   worldLandmarks: [world], timestampInMilliseconds: 0)
    let people = PoseLandmarkMap.poses(from: two)
    check(people.count == 2 && abs(people[1].confidence - 0.5) < 1e-5, "結果裡有幾個人就轉出幾個人，順序不變")
    check(people.first?.keypoints[0].worldPos != nil && people.last?.keypoints[0].worldPos == nil,
          "3D 位置各自對應到同一個人；缺的那個人留空")
    check(PoseLandmarkMap.poses(from: PoseLandmarkerResult(landmarks: [], worldLandmarks: [], timestampInMilliseconds: 0)).isEmpty,
          "沒有偵測到人時是空的")
    check(PoseLandmarkMap.landmarkIndex.count == 13 && Set(PoseLandmarkMap.landmarkIndex.map(\.landmark)).count == 13,
          "對照表共 13 個關節，沒有重複")
}

// MARK: - The real model

/// Collects the progress values an analysis reports.
/// Holds a running task so that it can be cancelled from inside its own callback.
private final class TaskSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<[FrameAnalysis], Never>?
    private var wanted = false
    func attach(_ task: Task<[FrameAnalysis], Never>) {
        lock.lock(); self.task = task; let cancelNow = wanted; lock.unlock()
        if cancelNow { task.cancel() }
    }
    func cancel() { lock.lock(); wanted = true; let t = task; lock.unlock(); t?.cancel() }
}

/// Somebody who leaves the app in the middle of an analysis: from the `leavesAt`th picture
/// on no picture can be read, until the analysis has waited for them to come back.
private final class LeavingUser: @unchecked Sendable {
    private let lock = NSLock()
    private let leavesAt: Set<Int>
    private var asked = 0, isAway = false
    private(set) var returns = 0
    init(leavesAt: Set<Int>) { self.leavesAt = leavesAt }

    func read(_ generator: AVAssetImageGenerator, _ time: CMTime) throws -> (image: CGImage, time: CMTime) {
        try lock.withLock {
            asked += 1
            if leavesAt.contains(asked) { isAway = true }
            if isAway { throw CancellationError() }
        }
        return try VideoAnalyzer.readPicture(generator, time)
    }

    func waitIfAway() async -> Bool {
        lock.withLock {
            guard isAway else { return false }
            isAway = false
            returns += 1
            return true
        }
    }
}

private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Double] = []
    func add(_ value: Double) { lock.lock(); stored.append(value); lock.unlock() }
    var values: [Double] { lock.lock(); defer { lock.unlock() }; return stored }
}

func testPoseDetector() async {
    print("\n— 骨架：MediaPipe 模型實際執行（畫面裡是程式畫的人形，不是照片） —")
    guard let modelPath = ProcessInfo.processInfo.environment["REPLAYCAM_POSE_MODEL"],
          FileManager.default.fileExists(atPath: modelPath) else {
        check(false, "找得到模型檔（run.sh 用 REPLAYCAM_POSE_MODEL 指給測試）"); return
    }
    var started = Date()
    let detector = PoseDetector(modelPath: modelPath)
    print("    模型載入 \(Int(Date().timeIntervalSince(started) * 1000)) 毫秒")
    check(detector.isReady, "模型載入成功")
    check(PoseDetector.modelName == "pose_landmarker_full" && modelPath.hasSuffix("/\(PoseDetector.modelName).task"),
          "測試用的就是 App 內建的那個模型檔")

    // ── Someone standing, upright picture ──
    let portrait = CGSize(width: 720, height: 1280)
    let figure = DrawnFigure.standing(centreX: 0.5, top: 0.12, height: 0.74, pictureSize: portrait)
    let picture = figure.image(size: portrait)
    started = Date()
    let poses = detector.detect(in: picture)
    print("    一張畫面 \(Int(Date().timeIntervalSince(started) * 1000)) 毫秒")
    check(poses.count == 1, "畫面裡有一個人時，辨識出一個人（實際 \(poses.count)）")
    guard let pose = poses.first else { return }
    func found(_ joint: CocoKeypoint) -> Keypoint { pose.keypoints[joint.rawValue] }

    let miss = figure.worstMiss(of: pose)
    check(miss.distance < 0.06, "13 個關節都落在畫的位置上（差最多的是 \(miss.joint)，差畫面的 \(String(format: "%.1f", miss.distance * 100))%）")
    check(usedJoints.allSatisfy { found($0).confidence > 0.5 },
          "看得清楚的人，每個關節的信心值都高（最低 \(String(format: "%.2f", usedJoints.map { found($0).confidence }.min() ?? 0))）")
    let pairs: [(CocoKeypoint, CocoKeypoint)] = [(.leftShoulder, .rightShoulder), (.leftElbow, .rightElbow), (.leftWrist, .rightWrist),
                                                 (.leftHip, .rightHip), (.leftKnee, .rightKnee), (.leftAnkle, .rightAnkle)]
    check(pairs.allSatisfy { found($0.0).x > found($0.1).x }, "左右沒有弄反：面對鏡頭的人，他的左側在畫面右邊")
    check([CocoKeypoint.leftEye, .rightEye, .leftEar, .rightEar].allSatisfy { found($0).confidence == 0 }, "眼睛與耳朵沒有資料")
    check(pose.boundingBox.minX > 0.15 && pose.boundingBox.maxX < 0.85 && pose.boundingBox.minY > 0.1 && pose.boundingBox.maxY < 0.9
          && pose.boundingBox.height > 0.5, "人的範圍和畫的位置相符")

    // 3D positions
    let worlds = usedJoints.compactMap { found($0).worldPos }
    check(worlds.count == usedJoints.count, "每個關節都有 3D 位置")
    if worlds.count == usedJoints.count {
        func y(_ a: CocoKeypoint, _ b: CocoKeypoint) -> Float { (found(a).worldPos!.y + found(b).worldPos!.y) / 2 }
        check(y(.leftShoulder, .rightShoulder) > y(.leftHip, .rightHip) + 0.2 && y(.leftHip, .rightHip) > y(.leftKnee, .rightKnee) + 0.2
              && y(.leftKnee, .rightKnee) > y(.leftAnkle, .rightAnkle) + 0.2, "3D 位置：y 向上，單位是公尺（肩 > 髖 > 膝 > 踝）")
        check(found(.leftShoulder).worldPos!.x > found(.rightShoulder).worldPos!.x + 0.15, "3D 位置：x 與畫面同方向")
        let span = simd_distance(found(.leftShoulder).worldPos!, found(.rightShoulder).worldPos!)
        check(span > 0.2 && span < 0.6, "3D 位置的尺寸合理：肩寬 \(String(format: "%.2f", span)) 公尺")
    }

    // Angles
    let angles = JointAngles.compute(for: pose)
    func angle(_ name: String) -> Double { angles.first { $0.name == name }?.degrees ?? -1 }
    check(angles.count == 8 && angles.allSatisfy(\.isValid), "八個角度都算得出來")
    check(angle("左膝") > 140 && angle("右膝") > 140 && angle("左髖") > 140 && angle("右髖") > 140,
          "站直的人，膝與髖接近打直（膝 \(Int(angle("左膝")))°／\(Int(angle("右膝")))°，髖 \(Int(angle("左髖")))°／\(Int(angle("右髖")))°）")
    check(angle("左肩") < 60 && angle("右肩") < 60, "手臂垂在身側，肩角度小（\(Int(angle("左肩")))°／\(Int(angle("右肩")))°）")

    // ── Sideways picture, person off-centre ──
    let landscape = CGSize(width: 1280, height: 720)
    let side = DrawnFigure.standing(centreX: 0.35, top: 0.08, height: 0.84, pictureSize: landscape)
    if let sidePose = detector.detect(in: side.image(size: landscape)).first {
        let sideMiss = side.worstMiss(of: sidePose)
        check(sideMiss.distance < 0.06, "橫式畫面、人不在正中央時位置也對（最大誤差 \(String(format: "%.1f", sideMiss.distance * 100))%）")
    } else { check(false, "橫式畫面裡辨識得出人") }

    // ── Each picture is judged on its own ──
    let nobody = detector.detect(in: emptyPicture(size: portrait))
    check(nobody.isEmpty, "沒有人的畫面不會憑空辨識出人")
    let again = detector.detect(in: picture).first
    check(again != nil && usedJoints.allSatisfy { abs(again!.keypoints[$0.rawValue].x - found($0).x) < 1e-4
                                               && abs(again!.keypoints[$0.rawValue].y - found($0).y) < 1e-4 },
          "同一張畫面再分析一次結果相同，不受前一張畫面影響")
    check(detector.detect(in: emptyPicture(size: CGSize(width: 64, height: 48))).isEmpty
          && detector.detect(in: emptyPicture(size: CGSize(width: 1920, height: 1080))).isEmpty,
          "很小或很大的畫面都能處理")

    // ── No model ──
    let missing = PoseDetector(modelPath: nil)
    check(!missing.isReady && missing.detect(in: picture).isEmpty, "App 裡找不到模型檔時不當機，結果是沒有辨識到人")
    let broken = FileManager.default.temporaryDirectory.appendingPathComponent("broken_model.task")
    try? Data((0..<4096).map { UInt8($0 & 0xFF) }).write(to: broken)
    let corrupt = PoseDetector(modelPath: broken.path)
    check(!corrupt.isReady && corrupt.detect(in: picture).isEmpty, "模型檔損壞時不當機，結果是沒有辨識到人")
    try? FileManager.default.removeItem(at: broken)

    // ── A whole clip: 1 s with the person on the left, then 1 s on the right ──
    let frameSize = CGSize(width: 1080, height: 1920)
    func jpeg(centreX: CGFloat) -> (Data, DrawnFigure) {
        let f = DrawnFigure.standing(centreX: centreX, top: 0.12, height: 0.74, pictureSize: frameSize)
        return (UIImage(cgImage: f.image(size: frameSize)).jpegData(compressionQuality: 0.8)!, f)
    }
    let (leftJPEG, leftFigure) = jpeg(centreX: 0.4), (rightJPEG, rightFigure) = jpeg(centreX: 0.6)
    let frames = (0..<60).map { TimestampedFrame(jpegData: $0 < 30 ? leftJPEG : rightJPEG, timestamp: 50 + Double($0) / 30) }
    guard let clip = try? await VideoExporter.export(frames: frames, fps: 30) else { check(false, "測試影片匯出成功"); return }

    let log = ProgressLog()
    started = Date()
    let analyses = await VideoAnalyzer(modelPath: modelPath).analyze(url: clip) { log.add($0) }
    print("    分析 2 秒影片（\(analyses.count) 張）耗時 \(String(format: "%.2f", Date().timeIntervalSince(started))) 秒")
    check((19...21).contains(analyses.count), "每秒取 10 張：2 秒的影片分析約 20 張（實際 \(analyses.count)）")
    check(analyses.first?.time == 0 && abs((analyses.last?.time ?? 0) - 2.0) < 0.05
          && zip(analyses, analyses.dropFirst()).allSatisfy { $0.time < $1.time }, "取樣時間從頭到尾平均分布、由小到大")
    check(analyses.allSatisfy { $0.imageSize == frameSize }, "記下每張畫面的尺寸（1080×1920）")
    check(analyses.allSatisfy { $0.poses.count == 1 && $0.angles.count == 8 }, "每一張都辨識出人並算出八個角度")
    let early = analyses.filter { $0.time < 0.9 }, late = analyses.filter { $0.time > 1.1 }
    check(!early.isEmpty && early.allSatisfy { leftFigure.worstMiss(of: $0.poses[0]).distance < 0.06 }
          && !late.isEmpty && late.allSatisfy { rightFigure.worstMiss(of: $0.poses[0]).distance < 0.06 },
          "骨架跟著人走：前一秒在左邊、後一秒在右邊，時間對得上")
    let reported = log.values
    check(reported.last == 1.0 && zip(reported, reported.dropFirst()).allSatisfy { $0 <= $1 } && reported.count == analyses.count + 1,
          "進度由 0 逐步回報到 1")

    check(analyses.allSatisfy { (0...(1.0 / 30 + 0.001)).contains($0.time - $0.pictureTime) },
          "分析的就是那一刻看得到的那一張畫面，不是附近的另一張")

    await testPoseAnalysis(of: clip, expecting: analyses, modelPath: modelPath)
    await testSpeedsOfVideo(modelPath: modelPath)

    // The page was closed while the analysis ran: the rest of the clip is not analysed.
    let stopLog = ProgressLog(), stopSwitch = TaskSwitch()
    let stoppable = VideoAnalyzer(modelPath: modelPath)
    started = Date()
    let running = Task {
        await stoppable.analyze(url: clip) { value in
            stopLog.add(value)
            if stopLog.values.count == 3 { stopSwitch.cancel() }
        }
    }
    stopSwitch.attach(running)
    let stopped = await running.value
    let stopReports = stopLog.values
    print("    分析到第 3 張時取消：回報了 \(stopReports.count) 次進度，耗時 \(String(format: "%.2f", Date().timeIntervalSince(started))) 秒")
    check(stopped.isEmpty && stopReports.count <= 4 && stopReports.last != 1.0,
          "分析到一半被取消（分析頁被關掉）：馬上停下來，剩下的畫面不再分析（共 20 張，取消後只回報了 \(stopReports.count) 次進度）")

    // The phone was locked while the analysis ran — twice, the second time just as it went on.
    let user = LeavingUser(leavesAt: [5, 6, 12])
    let interrupted = await VideoAnalyzer(modelPath: modelPath, read: { try user.read($0, $1) }, waitIfAway: { await user.waitIfAway() })
        .analyze(url: clip) { _ in }
    check(user.returns == 3 && interrupted.map(\.time) == analyses.map(\.time) && interrupted.allSatisfy { $0.poses.count == 1 },
          "分析到一半鎖定手機或離開 App：等使用者回來，從同一張接著分析，一張都不少（\(interrupted.count) 張）")
    // A part of the file cannot be read although the user is here.
    let holed = await VideoAnalyzer(modelPath: modelPath, read: { generator, time in
        if (0.7...1.3).contains(time.seconds) { throw CancellationError() }
        return try VideoAnalyzer.readPicture(generator, time)
    }, waitIfAway: { false }).analyze(url: clip) { _ in }
    check(holed.map(\.time) == analyses.map(\.time).filter { !(0.7...1.3).contains($0) } && holed.count > 10
          && holed.nearest(to: 1.0) == nil && holed.nearest(to: 0.65) != nil,
          "影片中間有一段讀不了：其他部分照常分析，那一段沒有骨架，而不是停在前一個骨架上")

    // The skeleton video made from that analysis has the skeleton on the person.
    let shoulder = early.first?.poses.first?.keypoints[CocoKeypoint.leftShoulder.rawValue]
    if let shoulder, let out = try? await SkeletonVideoExporter.export(url: clip, analyses: analyses, progress: { _ in }) {
        let probe = CGPoint(x: shoulder.x, y: shoulder.y)
        if let before = try? await readSamples(url: clip, probeAt: probe), let after = try? await readSamples(url: out, probeAt: probe) {
            let firstSecond: (DecodedSample) -> Bool = { $0.pts < 0.9 }
            check(before.samples.filter(firstSecond).allSatisfy { ($0.probe ?? 255) < 130 }
                  && after.samples.filter(firstSecond).allSatisfy { ($0.probe ?? 0) > 170 } && after.samples.count == before.samples.count,
                  "匯出的骨架影片：關節白點畫在人的肩膀上")
        } else { check(false, "骨架影片讀得回來") }
        try? FileManager.default.removeItem(at: out)
    } else { check(false, "分析結果可以拿去匯出骨架影片") }

    // A clip with nobody in it, and an analyzer without a model.
    let barFrames = (0..<30).map { TimestampedFrame(jpegData: makeFrameJPEG(progress: Double($0) / 60), timestamp: 80 + Double($0) / 30) }
    if let empty = try? await VideoExporter.export(frames: barFrames, fps: 30) {
        let none = await VideoAnalyzer(modelPath: modelPath).analyze(url: empty) { _ in }
        check(none.count >= 9 && none.allSatisfy { $0.poses.isEmpty && $0.angles.isEmpty }, "沒有人的影片：每張都是「沒有辨識到」")
        try? FileManager.default.removeItem(at: empty)
    } else { check(false, "空白測試影片匯出成功") }
    let noModel = await VideoAnalyzer(modelPath: nil).analyze(url: clip) { _ in }
    check(!noModel.isEmpty && noModel.allSatisfy { $0.poses.isEmpty }, "沒有模型時分析照樣跑完，結果是沒有辨識到人")
    let bogus = FileManager.default.temporaryDirectory.appendingPathComponent("not_a_video_pose.mp4")
    try? Data("hello".utf8).write(to: bogus)
    let unreadable = await VideoAnalyzer(modelPath: modelPath).analyze(url: bogus) { _ in }
    check(unreadable.isEmpty, "讀不了的影片回傳空結果，不當機")
    try? FileManager.default.removeItem(at: bogus); try? FileManager.default.removeItem(at: clip)
}

/// Somebody slides through the picture at a known speed: from the video to metres per second.
private func testSpeedsOfVideo(modelPath: String) async {
    let size = CGSize(width: 720, height: 1280), height: CGFloat = 0.42, seconds = 1.2
    let pixelsPerMetre = Double(height * size.height) / 1.7
    let from = 0.18, to = 0.82, speed = (to - from) * Double(size.width) / pixelsPerMetre / seconds
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("speed.mp4")
    defer { try? FileManager.default.removeItem(at: url) }
    let times = (0..<Int(seconds * 30)).map { Double($0) / 30 }
    do {
        try await makeTestVideo(at: url, size: size, frameTimes: times, endTime: seconds) { index, ctx, size in
            let figure = DrawnFigure.standing(centreX: from + (to - from) * times[index] / seconds, top: 0.3, height: height, pictureSize: size)
            ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)
            ctx.draw(figure.image(size: size), in: CGRect(origin: .zero, size: size))
        }
    } catch { check(false, "測試影片寫得出來（\(error)）"); return }
    let curves = ReadingCurves(await VideoAnalyzer(modelPath: modelPath).analyze(url: url) { _ in })
    let averages = JointPair.allCases.flatMap { [$0.left, $0.right] }.map { curves[Reading(measure: .speed, joint: $0)].extent(in: 0...seconds)?.average ?? 0 }
    print("    真正的速度是每秒 \(String(format: "%.2f", speed)) 公尺，量到的（12 個部位）：\(averages.map { String(format: "%.2f", $0) }.joined(separator: " "))")
    check(averages.allSatisfy { abs($0 / speed - 1) < 0.15 }, "人以已知的速度橫越畫面：每個部位量到的平均速度，和真正的差不到 15%")
}

/// What the analysis page shows while the analysis runs, and after it.
@MainActor
private func testPoseAnalysis(of clip: URL, expecting analyses: [FrameAnalysis], modelPath: String) async {
    // As on the page: the video plays while the analysis is still running ahead of it. (Every
    // picture takes a little longer to read here, so that the analysis of this short clip is
    // not over before the video has really begun.)
    let analysis = PoseAnalysis(), playback = ClipPlayer(url: clip)
    var frameCounts: [Int] = []
    let counting = analysis.objectWillChange.receive(on: DispatchQueue.main).sink {
        if !analysis.isFinished, frameCounts.last != analysis.frames.count { frameCounts.append(analysis.frames.count) }
    }
    playback.ready = analysis.ready
    let link = analysis.$ready.sink { playback.ready = $0 }
    var looks: [(clock: Double, position: Double, isFinished: Bool, hasSkeleton: Bool)] = []
    let watching = Task {
        while !Task.isCancelled {
            let position = playback.position
            if position > 0 {
                looks.append((ProcessInfo.processInfo.systemUptime, position, analysis.isFinished, analysis.frame(at: position)?.poses.isEmpty == false))
            }
            if position > 1.85 { break }
            try? await Task.sleep(for: .milliseconds(8))
        }
    }
    playback.start()
    await analysis.run(on: clip, with: VideoAnalyzer(modelPath: modelPath, read: { generator, time in
        Thread.sleep(forTimeInterval: 0.04)
        return try VideoAnalyzer.readPicture(generator, time)
    }))
    let end = Date().addingTimeInterval(4)
    while (looks.last?.position ?? 0) <= 1.85, Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    watching.cancel(); link.cancel(); counting.cancel(); playback.stop()

    check(frameCounts.count > analyses.count / 2 && zip(frameCounts, frameCounts.dropFirst()).allSatisfy { $0 < $1 },
          "分析中：結果一張一張跟著出來（看到 \(frameCounts.count) 次更新）")
    let playedBefore = looks.last { !$0.isFinished }?.position ?? 0
    check(playedBefore > 0.2, "邊分析邊播放：分析完成時，影片已經播到 \(String(format: "%.1f", playedBefore)) 秒")
    let hurried = zip(looks, looks.dropFirst()).filter { $1.position - $0.position > $1.clock - $0.clock + 0.08 || $1.position < $0.position }.count
    check(looks.count > 40 && (looks.last?.position ?? 0) > 1.85 && hurried == 0,
          "從頭到尾只播一次，用正常速度，沒有快轉、沒有跳回開頭（看了 \(looks.count) 次）")
    check(looks.allSatisfy(\.hasSkeleton), "播到哪裡，那裡就已經有骨架")
    check(analysis.isFinished && analysis.progress == 1 && analysis.foundSomebody
          && analysis.frames.map(\.time) == analyses.map(\.time)
          && Reading.all.allSatisfy { analysis.curves[$0] == ReadingCurves(analysis.frames)[$0] }, "分析完：結果完整，曲線也是用完整的結果算的")
    check(analysis.frame(at: 1.04)?.time == analyses.nearest(to: 1.04)?.time, "分析完：顯示的是影片目前時間的那一張")

    let closed = PoseAnalysis()
    let running = Task { await closed.run(on: clip, with: VideoAnalyzer(modelPath: modelPath)) }
    while closed.frames.count < 3 { try? await Task.sleep(for: .milliseconds(5)) }
    running.cancel()
    await running.value
    try? await Task.sleep(for: .milliseconds(100))
    check(!closed.isFinished && closed.frames.count < analyses.count, "分析到一半關掉頁面：不會變成「分析完成」（停在第 \(closed.frames.count) 張）")
}
