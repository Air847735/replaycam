import CoreVideo
import Foundation
import simd

/// Pose result page: the chart's data, the "current frame" lookup and the
/// colour bands of the angle cards.
func testAngleSeries() {
    print("\n— 骨架結果頁：圖表資料、目前畫面、角度顏色 —")
    /// A frame every 0.1 s; `values[i] == nil` means the joint was not recognised.
    func frames(_ name: String, _ values: [Double?]) -> [FrameAnalysis] {
        values.enumerated().map { i, v in
            FrameAnalysis(time: Double(i) * 0.1, poses: [],
                          angles: [JointAngle(name: name, degrees: v ?? 0, isValid: v != nil),
                                   JointAngle(name: "其他", degrees: 5, isValid: true)],
                          imageSize: .zero)
        }
    }
    let analyses = frames("左膝", [170, 150, nil, nil, 90, 100, nil, 120])
    let series = AngleSeries(angleName: "左膝", analyses: analyses)

    check(series.points.map(\.degrees) == [170, 150, 90, 100, 120], "只收有辨識到的畫面，依時間排列")
    check(series.points.map(\.segment) == [0, 0, 1, 1, 2], "中間沒辨識到的地方把曲線斷成幾段（實際 \(series.points.map(\.segment))）")
    check(series.points.map(\.id) == [0, 1, 2, 3, 4], "每個點有固定的識別碼")
    if let s = series.stats {
        check(s.min == 90 && s.max == 170 && abs(s.avg - 126) < 1e-9, "最小、最大、平均正確（\(s.min)、\(s.max)、\(s.avg)）")
    } else { check(false, "有資料時要算得出統計值") }
    check(abs((series.timeOfMinimum ?? -1) - 0.4) < 1e-9 && series.timeOfMaximum == 0, "找得到最小角度與最大角度發生的時間")
    check(abs((series.lastTime ?? -1) - 0.7) < 1e-9, "最後一個有效點的時間")
    check(series.nearest(to: 0.24)?.degrees == 150 && series.nearest(to: 0.26)?.degrees == 90,
          "游標所在時間取最近的有效點")

    let none = AngleSeries(angleName: "右膝", analyses: analyses)
    check(none.points.isEmpty && none.stats == nil && none.timeOfMinimum == nil && none.nearest(to: 0.3) == nil,
          "這個關節整支影片都沒辨識到時，沒有點也沒有統計值")
    let leading = AngleSeries(angleName: "左膝", analyses: frames("左膝", [nil, nil, 80, 85]))
    check(leading.points.map(\.segment) == [0, 0], "開頭沒辨識到不會多算一段")

    check(analyses.nearest(to: 0.31)?.time == analyses[3].time && analyses.nearest(to: -5)?.time == 0
          && analyses.nearest(to: 99)?.time == analyses.last?.time, "目前畫面取時間最接近的那一張")
    check([FrameAnalysis]().nearest(to: 1) == nil, "沒有分析結果時沒有目前畫面")

    check(AngleBand(degrees: 89.9) == .sharp && AngleBand(degrees: 90) == .bent
          && AngleBand(degrees: 119.9) == .bent && AngleBand(degrees: 120) == .open
          && AngleBand(degrees: 159.9) == .open && AngleBand(degrees: 160) == .straight,
          "角度顏色分界：90、120、160 度")
}

/// Joint-angle arithmetic: the angle at the middle joint, in 3D when available.
func testJointAngles() {
    print("\n— 骨架：關節角度計算 —")
    func kp(_ x: CGFloat, _ y: CGFloat, _ conf: Float = 1, world: SIMD3<Float>? = nil) -> Keypoint {
        Keypoint(x: x, y: y, confidence: conf, worldPos: world)
    }
    func near(_ a: Double, _ b: Double, _ tol: Double = 0.01) -> Bool { abs(a - b) < tol }

    // ── 2D (positions in the picture) ──
    check(near(JointAngles.degrees(kp(0.5, 0.3), kp(0.5, 0.5), kp(0.7, 0.5)), 90), "2D：直角算出 90°")
    check(near(JointAngles.degrees(kp(0.2, 0.5), kp(0.5, 0.5), kp(0.8, 0.5)), 180), "2D：三點成一直線算出 180°")
    check(near(JointAngles.degrees(kp(0.8, 0.5), kp(0.5, 0.5), kp(0.9, 0.5)), 0), "2D：完全折回算出 0°")
    check(near(JointAngles.degrees(kp(0.6, 0.4), kp(0.5, 0.5), kp(0.6, 0.5)), 45), "2D：45° 算得出來")
    check(JointAngles.degrees(kp(0.5, 0.5), kp(0.5, 0.5), kp(0.7, 0.5)) == 0, "2D：兩點重疊時回 0，不會當機或出現 NaN")
    let ab = JointAngles.degrees(kp(0.1, 0.2), kp(0.4, 0.6), kp(0.9, 0.3))
    let ba = JointAngles.degrees(kp(0.9, 0.3), kp(0.4, 0.6), kp(0.1, 0.2))
    check(near(ab, ba, 1e-9) && ab > 0 && ab < 180, "兩端對調，角度不變")

    // ── 3D (metres) takes over when all three joints have a position ──
    let w0 = SIMD3<Float>(0, 0, 0), wx = SIMD3<Float>(0.3, 0, 0), wz = SIMD3<Float>(0, 0, 0.3)
    // In the picture these three look like a straight line, but in depth they form a right angle.
    let straightIn2D = JointAngles.degrees(kp(0.2, 0.5, world: wx), kp(0.5, 0.5, world: w0), kp(0.8, 0.5, world: wz))
    check(near(straightIn2D, 90), "有 3D 位置時用 3D 算（畫面上看似 180°，實際是 90°；算出 \(String(format: "%.1f", straightIn2D))°）")
    let partial3D = JointAngles.degrees(kp(0.2, 0.5, world: wx), kp(0.5, 0.5, world: w0), kp(0.8, 0.5))
    check(near(partial3D, 180), "三點中有一點沒有 3D 位置時，退回用畫面位置算")
    check(JointAngles.degrees(kp(0, 0, world: w0), kp(0, 0, world: w0), kp(0, 0, world: wx)) == 0, "3D：兩點重疊時回 0")
    let obtuse = JointAngles.degrees(kp(0, 0, world: SIMD3(1, 0, 0)), kp(0, 0, world: w0), kp(0, 0, world: SIMD3(-1, 1, 0)))
    check(near(obtuse, 135), "3D：135° 算得出來")

    // ── A whole pose ──
    func pose(_ set: [CocoKeypoint: Keypoint]) -> PoseResult {
        var kps = Array(repeating: Keypoint(x: 0, y: 0, confidence: 0), count: CocoKeypoint.allCases.count)
        for (k, v) in set { kps[k.rawValue] = v }
        return PoseResult(boundingBox: .zero, confidence: 1, keypoints: kps)
    }
    // Left arm bent at a right angle, left leg straight; nothing on the right side.
    let angles = JointAngles.compute(for: pose([
        .leftShoulder: kp(0.4, 0.3), .leftElbow: kp(0.4, 0.4), .leftWrist: kp(0.5, 0.4),
        .leftHip: kp(0.4, 0.5), .leftKnee: kp(0.4, 0.7), .leftAnkle: kp(0.4, 0.9),
    ]))
    let byName = Dictionary(uniqueKeysWithValues: angles.map { ($0.name, $0) })
    check(angles.map(\.name) == ["左肘", "右肘", "左膝", "右膝", "左髖", "右髖", "左肩", "右肩"], "八個角度，順序固定")
    check(byName["左肘"]?.isValid == true && near(byName["左肘"]?.degrees ?? 0, 90), "左肘＝肩-肘-腕（90°）")
    check(byName["左膝"]?.isValid == true && near(byName["左膝"]?.degrees ?? 0, 180), "左膝＝髖-膝-踝（180°）")
    check(byName["左髖"]?.isValid == true && near(byName["左髖"]?.degrees ?? 0, 180), "左髖＝肩-髖-膝（180°）")
    check(byName["左肩"]?.isValid == true && near(byName["左肩"]?.degrees ?? 0, 0), "左肩＝肘-肩-髖（手臂貼身 0°）")
    check(["右肘", "右膝", "右髖", "右肩"].allSatisfy { byName[$0]?.isValid == false && byName[$0]?.degrees == 0 },
          "沒偵測到的那一側標為無效")

    // Confidence threshold: all three joints must be above 0.3.
    let unsure = JointAngles.compute(for: pose([
        .leftShoulder: kp(0.4, 0.3), .leftElbow: kp(0.4, 0.4, 0.3), .leftWrist: kp(0.5, 0.4),
        .rightShoulder: kp(0.6, 0.3, 0.31), .rightElbow: kp(0.6, 0.4, 0.31), .rightWrist: kp(0.7, 0.4, 0.31),
    ]))
    check(unsure.first { $0.name == "左肘" }?.isValid == false, "三點中有一點信心值不高於 0.3，這個角度不算")
    check(unsure.first { $0.name == "右肘" }?.isValid == true, "三點信心值都高於 0.3 才算有效")
    check(Set(JointAngleKind.allCases.map(\.name)).count == 8, "角度名稱不重複")
}

/// The skeleton drawn on exported video frames.
func testSkeletonRenderer() {
    print("\n— 骨架：畫到影片畫面上 —")
    let size = CGSize(width: 200, height: 400)
    // A dark grey frame to draw on.
    func greyBuffer() -> CVPixelBuffer {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        let buffer = pb!
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer), 40, CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return buffer
    }
    /// (r, g, b) at a point given in normalised top-left coordinates.
    func rgb(_ buffer: CVPixelBuffer, _ x: Double, _ y: Double) -> (Int, Int, Int) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly); defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        let px = min(w - 1, Int(x * Double(w))), py = min(h - 1, Int(y * Double(h)))
        let p = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
            + py * CVPixelBufferGetBytesPerRow(buffer) + px * 4
        return (Int(p[2]), Int(p[1]), Int(p[0]))
    }
    func isGrey(_ c: (Int, Int, Int)) -> Bool { abs(c.0 - 40) < 12 && abs(c.1 - 40) < 12 && abs(c.2 - 40) < 12 }

    var kps = Array(repeating: Keypoint(x: 0, y: 0, confidence: 0), count: CocoKeypoint.allCases.count)
    // Left upper arm: horizontal, near the top. Right upper arm: horizontal, lower down.
    kps[CocoKeypoint.leftShoulder.rawValue]  = Keypoint(x: 0.2, y: 0.25, confidence: 1)
    kps[CocoKeypoint.leftElbow.rawValue]     = Keypoint(x: 0.8, y: 0.25, confidence: 1)
    kps[CocoKeypoint.rightShoulder.rawValue] = Keypoint(x: 0.2, y: 0.75, confidence: 1)
    kps[CocoKeypoint.rightElbow.rawValue]    = Keypoint(x: 0.8, y: 0.75, confidence: 1)
    // A joint that is too uncertain to draw.
    kps[CocoKeypoint.leftWrist.rawValue]     = Keypoint(x: 0.8, y: 0.5, confidence: 0.2)
    let pose = PoseResult(boundingBox: .zero, confidence: 1, keypoints: kps)

    guard let out = SkeletonRenderer.render(pose, onto: greyBuffer(), outputSize: size) else {
        check(false, "畫得出骨架畫面"); return
    }
    check(CVPixelBufferGetWidth(out) == 200 && CVPixelBufferGetHeight(out) == 400, "輸出畫面是指定的尺寸")

    let left = rgb(out, 0.5, 0.25), right = rgb(out, 0.5, 0.75)
    check(left.2 > 200 && left.1 > 150 && left.0 < 110, "左側的骨頭是青藍色，而且畫在正確的高度（實際 \(left)）")
    check(right.0 > 200 && right.1 > 90 && right.1 < 170 && right.2 < 90, "右側的骨頭是橘色（實際 \(right)）")
    let joint = rgb(out, 0.2, 0.25)
    check(joint.0 > 200 && joint.1 > 200 && joint.2 > 200, "關節上有白點（實際 \(joint)）")
    // The shoulder line (left shoulder → right shoulder) runs down the left edge at x = 0.2.
    let shoulders = rgb(out, 0.2, 0.5)
    check(shoulders.2 > 200 && shoulders.0 < 110, "跨左右的骨頭用左側的顏色（實際 \(shoulders)）")
    check(isGrey(rgb(out, 0.5, 0.5)) && isGrey(rgb(out, 0.5, 0.05)) && isGrey(rgb(out, 0.95, 0.95)),
          "沒有骨架的地方保留原畫面")
    check(isGrey(rgb(out, 0.8, 0.5)) && isGrey(rgb(out, 0.8, 0.4)),
          "信心值太低的關節不畫，也不畫連到它的骨頭")
    check(Skeleton.side(of: .nose, .leftEye) == .left && Skeleton.side(of: .nose, .rightEye) == .right
          && Skeleton.side(of: .leftHip, .rightHip) == .left && Skeleton.side(of: .nose, .nose) == .center,
          "骨頭的左右判斷：任一端在左側算左，否則任一端在右側算右")
    check(Skeleton.edges.count == 16, "骨架共 16 條連線")
}
