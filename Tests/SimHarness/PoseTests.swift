import CoreVideo
import Foundation
import simd

/// The analysis page: curves, their scale, and which frame belongs to a moment.
func testReadingSeries() {
    print("\n— 骨架分析頁：曲線、刻度、目前畫面 —")
    /// A frame every 0.1 s; `values[i] == nil` means the joint was not recognised.
    func frames(_ kind: JointAngleKind, _ values: [Double?]) -> [FrameAnalysis] {
        values.enumerated().map { i, v in
            FrameAnalysis(time: Double(i) * 0.1, poses: [],
                          angles: [JointAngle(kind: kind, degrees: v ?? 0, isValid: v != nil),
                                   JointAngle(kind: .rightShoulder, degrees: 5, isValid: true)],
                          imageSize: .zero)
        }
    }
    func angle(_ joint: CocoKeypoint) -> Reading { Reading(measure: .angle, joint: joint) }
    let analyses = frames(.leftKnee, [170, 150, nil, nil, 90, 100, nil, 120])
    let curves = ReadingCurves(analyses), series = curves[angle(.leftKnee)]

    check(series.points.map(\.value) == [170, 150, 90, 100, 120], "只收有辨識到的畫面，依時間排列")
    check(series.points.map(\.run) == [0, 0, 1, 1, 2], "中間沒辨識到的地方把曲線斷成幾段（實際 \(series.points.map(\.run))）")
    if let whole = series.extent(in: 0...0.75) {
        check(whole.smallest.value == 90 && whole.largest.value == 170 && abs(whole.average - 126) < 1e-9,
              "最小、最大、平均正確（\(whole.smallest.value)、\(whole.largest.value)、\(whole.average)）")
        check(abs(whole.smallest.time - 0.4) < 1e-9 && whole.largest.time == 0, "找得到最小角度與最大角度發生的時間")
    } else { check(false, "有資料時要算得出統計值") }
    let part = series.extent(in: 0.45...0.75)
    check(part?.smallest.value == 100 && part?.largest.value == 120 && part?.average == 110,
          "選了一段時，只算那一段裡面的（實際 \(part?.smallest.value ?? -1)–\(part?.largest.value ?? -1)）")
    check(series.extent(in: 0.15...0.35) == nil, "選的那一段都沒辨識到時，沒有統計值")
    check(analyses.map { series.value(at: $0.time) } == [170, 150, nil, nil, 90, 100, nil, 120]
          && series.value(at: 0.05) == nil && series.value(at: 9) == nil && ReadingSeries().value(at: 0) == nil,
          "拿得到每一張畫面自己的數字，沒辨識到的那幾張沒有數字")

    let none = curves[angle(.rightKnee)]
    check(none.points.isEmpty && none.extent(in: 0...1) == nil, "這個關節整支影片都沒辨識到時，沒有點也沒有統計值")
    check(ReadingCurves(frames(.leftKnee, [nil, nil, 80, 85]))[angle(.leftKnee)].points.map(\.run) == [0, 0], "開頭沒辨識到不會多算一段")

    // One frame after the other, as they come in while the analysis runs.
    var growing = ReadingCurves()
    for frame in analyses { growing.add(frame) }
    check(growing[angle(.leftKnee)] == series && growing[angle(.leftHip)].points.isEmpty, "分析中一張一張加進來，結果和一次算完相同")
    check(growing[angle(.rightShoulder)].points.count == 8, "八個角度各自成一條曲線")

    // ── Scale ──
    func scale(_ degrees: Double...) -> ClosedRange<Double> { ReadingScale(of: .angle, showing: degrees).bounds }
    check(scale(40, 175) == 30...180 && scale(100, 160) == 90...165, "刻度取剛好包住曲線的整數範圍（實際 \(scale(40, 175))、\(scale(100, 160))）")
    check(scale(160, 178) == 135...180 && scale(2, 10) == 0...45 && scale(90) == 60...105,
          "幾乎不動的關節，刻度至少 45 度，小晃動不會被放大成大起伏（實際 \(scale(160, 178))、\(scale(2, 10))、\(scale(90))）")
    check(scale() == 0...180, "沒有資料時刻度是 0–180")
    var fits = true, lines = Set<Int>()
    for low in stride(from: 0.0, through: 180, by: 1) {
        for high in stride(from: low, through: 180, by: 1) {
            let scale = ReadingScale(of: .angle, showing: [low, high])
            fits = fits && scale.bounds.contains(low) && scale.bounds.contains(high)
                && scale.bounds.lowerBound >= 0 && scale.bounds.upperBound <= 180
            lines.insert(scale.lines.count)
        }
    }
    check(fits && lines.isSubset(of: [2, 3, 4]), "任何範圍都包得住曲線、不超出 0–180，橫線固定 2–4 條（實際 \(lines.sorted())）")
    let kneeScale = ReadingScale(of: .angle, showing: [40, 175])
    check(kneeScale.lines == [45, 90, 135] && kneeScale.height(of: 30) == 0 && kneeScale.height(of: 180) == 1
          && abs(kneeScale.height(of: 105) - 0.5) < 1e-9, "角度換成圖上的高度")
    let both = ReadingCurves([FrameAnalysis(time: 0, poses: [], angles: [JointAngle(kind: .leftKnee, degrees: 60, isValid: true),
                                                                         JointAngle(kind: .rightKnee, degrees: 150, isValid: true)], imageSize: .zero)])
    func knees(left: Bool, right: Bool) -> ReadingRow { ReadingRow(measure: .angle, pair: .knee, showsLeft: left, showsRight: right) }
    check(both.scale(for: knees(left: true, right: true)).bounds == 45...165, "左右兩側用同一個刻度，才能直接比較")
    check(both.scale(for: knees(left: true, right: false)).bounds == ReadingScale(of: .angle, showing: [60]).bounds, "只看一側時，刻度只照那一側")

    func speedScale(_ values: Double...) -> ReadingScale { ReadingScale(of: .speed, showing: values) }
    check(speedScale(0.4, 3.4).bounds == 0...4 && speedScale(3.4).lines == [1, 2, 3] && speedScale(6.5).lines == [2, 4, 6]
          && speedScale(12).bounds == 0...15, "速度的刻度從 0 開始，到比最快再高一點的整數")
    check(speedScale(0.1).bounds == 0...1 && speedScale().bounds == 0...1, "幾乎沒動的部位，刻度至少到每秒 1 公尺，不會被放大成大起伏")
    let tops = stride(from: 0.0, through: 60, by: 0.1).map { ($0, speedScale($0)) }
    check(tops.allSatisfy { $1.bounds.contains($0) && (1...3).contains($1.lines.count) && $1.lines.allSatisfy($1.bounds.contains) },
          "任何速度都包得住，橫線固定 1–3 條")

    // ── The frame that belongs to a moment ──
    let last = analyses.last?.time ?? 0
    check(analyses.nearest(to: 0.31)?.time == analyses[3].time && analyses.nearest(to: 0)?.time == 0
          && analyses.nearest(to: last + 0.15)?.time == last, "目前畫面取時間最接近的那一張")
    check(analyses.nearest(to: last + 0.25) == nil && analyses.nearest(to: -5) == nil, "附近沒有分析過的畫面時，不拿很遠的骨架來充數")
    check([FrameAnalysis]().nearest(to: 1) == nil, "沒有分析結果時沒有目前畫面")
}

/// Which angles and speeds are shown below the video.
func testReadingChoice() {
    print("\n— 骨架分析頁：選擇要看的角度和速度 —")
    func angle(_ joint: CocoKeypoint) -> Reading { Reading(measure: .angle, joint: joint) }
    func speed(_ joint: CocoKeypoint) -> Reading { Reading(measure: .speed, joint: joint) }

    check(Reading.all.count == 20 && Set(Reading.all).count == 20, "一共可以選 8 個角度、12 個速度")
    check(Measure.angle.pairs.map(\.name) == ["肩膀", "手肘", "髖部", "膝蓋"] && Measure.speed.pairs == JointPair.allCases,
          "手腕和腳踝沒有角度可看，速度每個部位都有；由上到下排列")
    check(Set(Measure.angle.pairs.flatMap { [JointAngleKind(at: $0.left), JointAngleKind(at: $0.right)] }) == Set(JointAngleKind.allCases)
          && JointAngleKind(at: .leftWrist) == nil && JointAngleKind(at: .nose) == nil, "可以選的角度剛好就是算得出來的那八個")
    check(JointPair.allCases.allSatisfy { $0.left.side == .left && $0.right.side == .right }, "左右沒有對調")

    // ── What is shown as long as nothing was chosen ──
    let usual = ReadingChoice.standard
    check(usual.readings == Set(Reading.all.filter { $0.measure == .angle }) && usual.groups.count == 1
          && usual.groups[0].rows.map(\.pair) == Measure.angle.pairs && usual.groups[0].sides == [.left, .right],
          "沒有選過的時候：八個角度全部顯示，和以前一樣")

    // ── Choosing ──
    var choice = ReadingChoice.standard
    choice.choose(all: false, of: .angle)
    check(choice.readings.isEmpty && choice.groups.isEmpty && choice.summary.isEmpty, "可以全部取消，下面就沒有東西")
    choice.toggle(speed(.rightWrist)); choice.toggle(angle(.leftKnee)); choice.toggle(angle(.rightKnee)); choice.toggle(angle(.leftElbow))
    check(choice.count(of: .angle) == 3 && choice.count(of: .speed) == 1 && choice.contains(speed(.rightWrist)) && !choice.contains(speed(.leftWrist)),
          "一個一個選，左右分開")
    let groups = choice.groups
    check(groups.map(\.measure) == [.angle, .speed] && groups[0].rows.map(\.pair) == [.elbow, .knee] && groups[1].rows.map(\.pair) == [.wrist],
          "表格先列角度、再列速度，只有選到的部位才有一列")
    check(groups[0].sides == [.left, .right] && groups[1].sides == [.right], "只選了右側時，不留左側的欄位")
    check(groups[0].rows[0].reading(.left) == angle(.leftElbow) && groups[0].rows[0].reading(.right) == nil
          && groups[0].rows[1].readings == [angle(.leftKnee), angle(.rightKnee)], "同一列裡，沒選的那一側空著")
    check(choice.summary == "左手肘、膝蓋的角度，右手腕的速度", "用一句話說出選了什麼（\(choice.summary)）")
    check(choice.counts == "3 個角度、1 個速度" && usual.counts == "8 個角度" && ReadingChoice(rawValue: "")?.counts == "不顯示",
          "設定頁上用數量表示（\(choice.counts)）")
    choice.toggle(speed(.rightWrist))
    check(!choice.contains(speed(.rightWrist)) && choice.groups.count == 1, "再點一次就取消")
    choice.choose(all: true, of: .speed)
    check(choice.count(of: .speed) == 12 && choice.count(of: .angle) == 3, "全選只影響正在選的那一種")

    // ── In the settings. The words are saved on the user's phone: they must never change. ──
    check(ReadingChoice.standard.rawValue == "angle.shoulder.left,angle.shoulder.right,angle.elbow.left,angle.elbow.right,"
          + "angle.hip.left,angle.hip.right,angle.knee.left,angle.knee.right", "存進設定的文字固定不變（角度）")
    var speeds = ReadingChoice(rawValue: "") ?? .standard
    speeds.choose(all: true, of: .speed)
    check(speeds.rawValue == "speed.shoulder.left,speed.shoulder.right,speed.elbow.left,speed.elbow.right,speed.wrist.left,speed.wrist.right,"
          + "speed.hip.left,speed.hip.right,speed.knee.left,speed.knee.right,speed.ankle.left,speed.ankle.right", "存進設定的文字固定不變（速度）")
    var survives = true, random = SystemRandomNumberGenerator()
    for _ in 0..<300 {
        var some = ReadingChoice(rawValue: "")!
        for reading in Reading.all where Bool.random(using: &random) { some.toggle(reading) }
        survives = survives && ReadingChoice(rawValue: some.rawValue) == some
    }
    check(survives, "任何選法存進去再讀出來都一樣，包含什麼都不選")
    check(ReadingChoice(rawValue: "angle.elbow.left,power.knee.right,speed.toe.left")?.readings == [angle(.leftElbow)]
          && ReadingChoice(rawValue: "abc") == nil, "看不懂的內容略過；整串都看不懂就用預設")

    // ── How the figures are written ──
    check(Measure.angle.figure(141.6) == "142°" && Measure.speed.figure(3.449) == "3.4" && Measure.speed.figure(12.96) == "13.0"
          && Measure.angle.unit == nil && Measure.speed.unit == "m/s", "角度寫到整數，速度寫到小數一位")
    check(Measure.angle.spoken(141.6) == "142 度" && Measure.speed.spoken(3.449) == "每秒 3.4 公尺", "旁白唸得出單位")
    check(Measure.angle.mark(90) == "90°" && Measure.speed.mark(2) == "2" && Measure.speed.mark(0.5) == "0.5", "圖表的刻度不寫多餘的小數")
}

/// Tapping joints on the drawn body, from the smallest iPhone turned sideways to an iPad.
func testBodyLayout() {
    print("\n— 骨架：在人形上點部位 —")
    let rooms = [CGSize(width: 300, height: 250), CGSize(width: 335, height: 266), CGSize(width: 347, height: 282), CGSize(width: 362, height: 410),
                 CGSize(width: 394, height: 460), CGSize(width: 560, height: 520)]
    var right = 0, wrong: [String] = [], lying: [String] = [], outside: [String] = []
    for room in rooms {
        let layout = BodyLayout(in: room), size = "\(Int(room.width))×\(Int(room.height))"
        for measure in Measure.allCases {
            let joints = measure.pairs.flatMap { [$0.left, $0.right] }
            for joint in joints {
                let ring = layout.point(joint), name = layout.nameMiddle(of: joint), outwards: CGFloat = joint.side == .left ? -1 : 1
                // The middle of the ring, its edge all round, and both characters of the name.
                let touches = [ring, CGPoint(x: name.x - 6, y: name.y), CGPoint(x: name.x + 6, y: name.y), CGPoint(x: name.x + outwards * 12, y: name.y)]
                    + stride(from: 0.0, to: 2 * .pi, by: .pi / 4).map { CGPoint(x: ring.x + 11 * cos($0), y: ring.y + 11 * sin($0)) }
                for touch in touches {
                    if layout.joint(at: touch, among: measure.pairs) == joint { right += 1 } else { wrong.append("\(size) \(joint)") }
                }
                // A name is about 13 pt high.
                let word = CGRect(x: name.x - 13, y: name.y - 6.5, width: 26, height: 13)
                if !CGRect(origin: .zero, size: room).insetBy(dx: 4, dy: 4).contains(word) { outside.append("\(size) \(joint)") }
                for other in joints where other != joint {
                    let ring = layout.point(other)
                    let gap = hypot(ring.x - ring.x.clamped(to: word.minX...word.maxX), ring.y - ring.y.clamped(to: word.minY...word.maxY))
                    if gap < BodyLayout.ring / 2 || layout.nameMiddle(of: other).distance(to: name) < 13 { lying.append("\(size) \(joint)–\(other)") }
                }
            }
        }
        if !CGRect(origin: .zero, size: room).contains(BodyFigure.outline(height: layout.height, x: layout.middle, top: layout.top).boundingRect) {
            outside.append("\(size) body")
        }
    }
    check(wrong.isEmpty && right == rooms.count * 20 * 12, "按圓圈的任何一處、或按名稱，選到的都是那個部位（\(right) 次）\(wrong.prefix(4))")
    check(lying.isEmpty, "名稱不會壓到別的部位的圓圈或名稱 \(lying.prefix(4))")
    check(outside.isEmpty, "人形和名稱都在框裡面 \(outside.prefix(4))")
    let layout = BodyLayout(in: rooms[1])
    check(layout.joint(at: CGPoint(x: 5, y: 5), among: JointPair.allCases) == nil && layout.joint(at: CGPoint(x: layout.middle, y: layout.top + 8), among: JointPair.allCases) == nil,
          "按到空白的地方或頭，什麼都不會選到")
    check(layout.joint(at: layout.point(.leftWrist), among: Measure.angle.pairs) != .leftWrist, "選角度時沒有手腕可以選")
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
}

/// How high the table below the video is, and its rows.
func testReadingTableLayout() {
    print("\n— 骨架：表格的高度 —")
    func layout(_ codes: String) -> ReadingTableLayout { ReadingTableLayout(ReadingChoice(rawValue: codes)?.groups ?? []) }
    let four = ReadingTableLayout(ReadingChoice.standard.groups), one = layout("speed.wrist.right"), none = layout("")
    let mixed = layout("angle.knee.left,angle.knee.right,speed.wrist.right,speed.ankle.left")
    var everything = ReadingChoice.standard
    everything.choose(all: true, of: .speed)
    let ten = ReadingTableLayout(everything.groups)

    // An iPhone of the usual size: 874 pt high, rows of 48 pt.
    func height(_ layout: ReadingTableLayout) -> CGFloat { layout.height(usualRow: 48, screen: 874) }
    check(height(four) == 28 + 4 * 48 && four.rows(in: height(four)) == .init(height: 48, scrolls: false), "預設的四列角度：高度和以前一樣，每列 48")
    check(height(one) == 28 + 72 && one.rows(in: height(one)) == .init(height: 72, scrolls: false), "只看一項：列變高，但不超過 1.5 倍，多出來的地方給影片")
    check(height(mixed) == 56 + 192 && mixed.rows(in: height(mixed)) == .init(height: 64, scrolls: false), "角度一列、速度兩列：兩個標題，三列平分四列的高度")
    check(height(none) == 28 && none.rows(in: 28).scrolls == false, "什麼都不選：只留一行，放「選擇」")
    let shown = height(ten), rows = ten.rows(in: shown)
    check(shown > 248 && shown < 874 * 0.32 && rows.scrolls && rows.height >= 40, "全部都選：不超過畫面的三分之一，用捲的（每列 \(Int(rows.height))）")

    // Wherever the table ends, a row is cut there.
    var cuts: [CGFloat] = []
    for height in stride(from: CGFloat(200), through: 440, by: 1) {
        let rows = ten.rows(in: height)
        guard rows.scrolls else { continue }
        let inAngles = (height - 28) / rows.height, inSpeeds = (height - 56 - 4 * rows.height) / rows.height
        let row = inAngles < 4 ? inAngles : inSpeeds
        cuts.append(row - row.rounded(.down))
        if rows.height < 40 || rows.height > 60 { cuts.append(9) }
    }
    check(cuts.count > 200 && cuts.allSatisfy { $0 > 0.45 && $0 < 0.55 }, "放不下時，最下面那一列一定只露出一半，看得出還有（露出 \(Int((cuts.min() ?? 0) * 100))–\(Int((cuts.max() ?? 0) * 100))%）")
    check(ten.rows(in: 28 * 2 + 10 * 40) == .init(height: 40, scrolls: false), "剛好放得下就不用捲")
}

/// How fast the joints move: from places in the picture to metres per second.
func testJointSpeeds() {
    print("\n— 骨架：各部位的速度 —")
    let picture = CGSize(width: 1080, height: 1920), tall = 1.7
    /// Somebody 1.7 m tall, `size` of the picture high. `at` moves a joint from where it is when
    /// standing, in metres to the right and down.
    func frame(_ time: Double, pictureTime: Double? = nil, size: CGFloat = 0.6, sure: (CocoKeypoint) -> Float = { _ in 1 },
               has3D: Bool = true, at moved: (CocoKeypoint, Double) -> (Double, Double)) -> FrameAnalysis {
        let pixelsPerMetre = Double(size * picture.height) / tall
        let standing = DrawnFigure.standing(centreX: 0.5, top: 0.2, height: size, pictureSize: picture).joints
        var keypoints = Array(repeating: Keypoint(x: 0, y: 0, confidence: 0), count: CocoKeypoint.allCases.count)
        for (joint, place) in standing {
            let (right, down) = moved(joint, pictureTime ?? time)
            let x = Double(place.x * picture.width) + right * pixelsPerMetre, y = Double(place.y * picture.height) + down * pixelsPerMetre
            keypoints[joint.rawValue] = Keypoint(x: x / picture.width, y: y / picture.height, confidence: sure(joint),
                                                 worldPos: has3D ? SIMD3(Float(x / pixelsPerMetre), Float(-y / pixelsPerMetre), 0) : nil)
        }
        return FrameAnalysis(time: time, pictureTime: pictureTime, poses: [PoseResult(boundingBox: .zero, confidence: 1, keypoints: keypoints)],
                             angles: [], imageSize: picture)
    }
    let joints = JointPair.allCases.flatMap { [$0.left, $0.right] }
    func speeds(_ frames: [FrameAnalysis]) -> [[CocoKeypoint: Double]] { frames.indices.map { JointSpeeds.compute(at: $0, in: frames) } }
    func all(_ found: [CocoKeypoint: Double], are speed: Double, within: Double = 1e-6) -> Bool {
        found.count == joints.count && found.values.allSatisfy { abs($0 - speed) < within }
    }
    let times = (0...12).map { Double($0) * 0.1 }

    // ── Known speeds ──
    let walking = speeds(times.map { frame($0) { _, t in (2 * t, 0) } })
    check(walking[1...11].allSatisfy { all($0, are: 2) }, "整個人每秒橫移 2 公尺：12 個部位都算出 2（實際手腕 \(String(format: "%.3f", walking[5][.leftWrist] ?? -1))）")
    check(walking[0].isEmpty && walking[12].isEmpty, "第一張和最後一張沒有前後可以比，不給數字")
    let closer = speeds(times.map { frame($0, size: 0.3) { _, t in (2 * t, 0) } })
    check(closer[1...11].allSatisfy { all($0, are: 2) }, "同一個人離鏡頭遠一倍、在畫面上小一半，速度還是 2")
    let slanted = speeds(times.map { frame($0) { _, t in (3 * t, -4 * t) } })
    check(slanted[1...11].allSatisfy { all($0, are: 5) }, "斜著動時算的是合起來的速度（橫 3、直 4，合起來 5）")
    // Nothing on the page can be drawn with a figure that is not a number.
    let broken = speeds(times.map { frame($0) { joint, t in (joint == .leftAnkle && t > 0.45 && t < 0.55 ? .nan : 2 * t, 0) } })
    check(broken.allSatisfy { $0.values.allSatisfy(\.isFinite) } && broken[1].count == joints.count && broken[5][.leftAnkle] == nil,
          "模型給出不是數字的位置時，那個部位不給速度，不會傳到畫面上")
    let still = speeds(times.map { frame($0) { _, _ in (0, 0) } })
    check(still[1...11].allSatisfy { all($0, are: 0) }, "站著不動是 0")
    let falling = speeds(times.map { frame($0) { _, t in (0, 4.9 * t * t) } })
    check((1...11).allSatisfy { all(falling[$0], are: 9.8 * times[$0]) }, "越來越快的動作（自由落下），每一刻的速度都對")

    // A hand waving to and fro once every 0.72 s, like the arms of a runner.
    let rate = 2 * Double.pi / 0.72, swing = 0.42
    var highest: [Double] = []
    for shift in stride(from: 0, to: 0.1, by: 0.01) {
        let waving = speeds(stride(from: shift, to: 2.2, by: 0.1).map { frame($0) { joint, t in joint == .rightWrist ? (swing * sin(rate * t), 0) : (0, 0) } })
        highest.append(waving.compactMap { $0[.rightWrist] }.max() ?? 0)
    }
    let share = highest.map { $0 / (swing * rate) }
    check(share.allSatisfy { $0 > 0.88 && $0 < 1.01 }, "來回擺動的手：最高速度抓得到九成左右，不會誇大（\(Int((share.min() ?? 0) * 100))–\(Int((share.max() ?? 0) * 100))%）")

    // ── Left taken for right ──
    /// Somebody seen from the side, running on the spot: a stride takes `stride` seconds and
    /// starts at `phase`. In one picture the model may take the left leg for the right one.
    func running(stride: Double, phase: Double = 0, mixedUp: Int? = nil, sure: @escaping (CocoKeypoint, Double) -> Float = { _, _ in 1 }) -> [FrameAnalysis] {
        times.enumerated().map { index, time in
            frame(time, sure: { sure($0, time) }) { joint, t in
                let isLeg = [CocoKeypoint.leftKnee, .rightKnee, .leftAnkle, .rightAnkle].contains(joint)
                let isLeft = (joint.side == .left) != (isLeg && index == mixedUp)
                let turn = 2 * .pi * (t / stride + phase) + (isLeft ? 0 : .pi)
                // Seen from the side, both legs are in the same place when standing.
                let toMiddle = joint.side == .left ? -1.0 : 1.0
                switch joint {
                case .leftAnkle, .rightAnkle: return (toMiddle * 0.08 * tall + 0.42 * cos(turn), -0.12 * max(0, sin(turn)))
                case .leftKnee, .rightKnee: return (toMiddle * 0.075 * tall + 0.22 * cos(turn), 0)
                default: return (0, 0)
                }
            }
        }
    }
    func difference(_ a: [FrameAnalysis], _ b: [FrameAnalysis], of joints: [CocoKeypoint]) -> [Double] {
        zip(speeds(a), speeds(b)).flatMap { one, other in joints.compactMap { joint in one[joint].map { abs($0 - (other[joint] ?? 0)) } } }
    }
    // With one leg out of sight there is nothing to compare, so nothing can be exchanged.
    let changed = [0.4, 0.45, 0.5, 0.6, 0.72, 1.0].flatMap { stride in
        (0..<8).flatMap { eighth in
            difference(running(stride: stride, phase: Double(eighth) / 8, sure: { joint, _ in joint == .rightKnee || joint == .rightAnkle ? 0 : 1 }),
                       running(stride: stride, phase: Double(eighth) / 8), of: [.leftKnee, .leftAnkle])
        }
    }
    check(changed.count > 1000 && changed.allSatisfy { $0 < 1e-4 }, "側面跑步、兩腳一直交錯：從衝刺到慢跑，沒認反就不會去動它")
    var misses: [Double] = [], topShares: [Double] = []
    for eighth in 0..<8 {
        let right = running(stride: 0.72, phase: Double(eighth) / 8)
        for odd in 1...11 {
            let mixed = running(stride: 0.72, phase: Double(eighth) / 8, mixedUp: odd)
            misses += difference(right, mixed, of: [.leftAnkle, .rightAnkle])
            topShares.append((speeds(mixed).compactMap { $0[.leftAnkle] }.max() ?? 0) / (speeds(right).compactMap { $0[.leftAnkle] }.max() ?? 1))
        }
    }
    let average = misses.reduce(0, +) / Double(max(1, misses.count)), highestShare = topShares.max() ?? 9
    check(average < 0.1 && highestShare < 1.3, "跑步中有一張把左右腳認反：速度平均只差 \(String(format: "%.2f", average)) m/s，最高速度最多到原來的 \(Int(highestShare * 100))%")
    let unsure = { (joint: CocoKeypoint, time: Double) -> Float in joint == .leftAnkle && time == times[3] ? 0.1 : 1 }
    check((difference(running(stride: 1, sure: unsure), running(stride: 1, mixedUp: 5, sure: unsure), of: [.leftAnkle, .rightAnkle]).max() ?? 9) < 1e-4,
          "前後有一張看不清楚其中一隻腳時，還是看得出哪一張認反了")

    // ── Pictures that are not evenly spaced ──
    // 30 pictures a second: the one seen at a moment began up to 1/30 s earlier.
    let uneven = stride(from: 0.0, to: 1.3, by: 4.0 / 39).map { moment in
        frame(moment, pictureTime: (moment * 30).rounded(.down) / 30) { _, t in (2 * t, 0) }
    }
    check(speeds(uneven)[1..<(uneven.count - 1)].allSatisfy { all($0, are: 2) }, "兩張畫面的間隔有長有短：照畫面真正的時間算，速度不受影響")
    // 6 pictures a second: some are looked at twice.
    let slowVideo = times.map { moment in frame(moment, pictureTime: (moment * 6 + 1e-6).rounded(.down) / 6) { _, t in (2 * t, 0) } }
    let fromSlowVideo = speeds(slowVideo).compactMap { $0[.leftHip] }
    check(fromSlowVideo.count >= 9 && fromSlowVideo.allSatisfy { abs($0 - 2) < 1e-6 }, "影片本身一秒沒幾張、同一張被看到兩次：不會算成一下停住一下很快")

    // ── What is not known ──
    var hidden = times.map { t in frame(t, sure: { $0 == .leftWrist && t == 0.5 ? 0.2 : 1 }) { _, t in (2 * t, 0) } }
    var found = speeds(hidden)
    check((4...6).allSatisfy { found[$0][.leftWrist] == nil && found[$0].count == joints.count - 1 } && found[3][.leftWrist] != nil && found[7][.leftWrist] != nil,
          "某一張看不清楚左手腕：那一張和前後兩張沒有左手腕的速度，其他部位不受影響")
    hidden = times.filter { !(0.45...0.95).contains($0) }.map { frame($0) { _, t in (2 * t, 0) } }
    found = speeds(hidden)
    let edge = hidden.firstIndex { $0.time > 0.95 } ?? 0
    check(found[edge].isEmpty && found[edge - 1].isEmpty && !found[edge + 1].isEmpty && !found[edge - 2].isEmpty, "影片中間有一段讀不到：不跨過那一段去算")
    check(speeds(times.map { frame($0, has3D: false) { _, t in (2 * t, 0) } }).allSatisfy(\.isEmpty), "不知道身體有多大時（沒有 3D 位置），不給速度")
    let nobody = times.map { FrameAnalysis(time: $0, poses: [], angles: [], imageSize: picture) }
    check(speeds(nobody).allSatisfy(\.isEmpty) && speeds([nobody[0]]).allSatisfy(\.isEmpty), "沒有人的畫面沒有速度，也不當機")

    // ── As curves ──
    let frames = times.map { frame($0) { joint, t in joint == .rightAnkle ? (0.3 * sin(6 * t), 0) : (t * t, 0) } }
    let whole = ReadingCurves(frames)
    var growing = ReadingCurves()
    for frame in frames { growing.add(frame) }
    let speedReadings = Reading.all.filter { $0.measure == .speed }
    check(speedReadings.allSatisfy { whole[$0].points.map(\.time) == Array(times[1...11]) && growing[$0].points == whole[$0].points.filter { $0.time < 1.05 } },
          "分析中一張一張加進來：速度晚兩張出現，出現之後就不再變")
    check(whole[Reading(measure: .speed, joint: .leftKnee)].value(at: times[4]) == JointSpeeds.compute(at: 4, in: frames)[.leftKnee], "曲線上的數字就是那一刻的速度")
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
    // Strokes are sized for a picture 1080 pixels on its shorter side.
    let size = CGSize(width: 1080, height: 2160)
    // A dark grey frame to draw on.
    func greyBuffer(_ size: CGSize) -> CVPixelBuffer {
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

    guard let out = SkeletonRenderer.render(pose, onto: greyBuffer(size), outputSize: size) else {
        check(false, "畫得出骨架畫面"); return
    }
    check(CVPixelBufferGetWidth(out) == 1080 && CVPixelBufferGetHeight(out) == 2160, "輸出畫面是指定的尺寸")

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

    // Stroke sizes follow the picture's shorter side, so the skeleton looks the
    // same on a video of any resolution.
    /// How many rows in the column at `x` (around the height `y`) satisfy `matches`.
    func rows(in buffer: CVPixelBuffer, x: Double, around y: Double, where matches: ((Int, Int, Int)) -> Bool) -> Int {
        let h = Double(CVPixelBufferGetHeight(buffer))
        let middle = Int(y * h)
        return ((middle - 40)...(middle + 40)).filter { matches(rgb(buffer, x, (Double($0) + 0.5) / h)) }.count
    }
    func isWhite(_ c: (Int, Int, Int)) -> Bool { c.0 > 200 && c.1 > 200 && c.2 > 200 }
    let bone = rows(in: out, x: 0.5, around: 0.25) { !isGrey($0) }
    let dot = rows(in: out, x: 0.2, around: 0.25, where: isWhite)
    check(bone == 4 && abs(dot - 10) <= 1, "短邊 1080 的畫面：骨頭粗 4 像素、關節白點直徑 10 像素（實際 \(bone)、\(dot)）")
    let half = CGSize(width: 540, height: 1080)
    if let small = SkeletonRenderer.render(pose, onto: greyBuffer(half), outputSize: half) {
        let bone = rows(in: small, x: 0.5, around: 0.25) { !isGrey($0) }
        let dot = rows(in: small, x: 0.2, around: 0.25, where: isWhite)
        check(bone == 2 && abs(dot - 5) <= 1, "畫面小一半，線和點也跟著小一半（實際 \(bone)、\(dot)）")
    } else { check(false, "小畫面畫得出骨架") }
    check(SkeletonRenderer.strokeScale(for: CGSize(width: 1080, height: 1920)) == 1
          && SkeletonRenderer.strokeScale(for: CGSize(width: 1920, height: 1080)) == 1
          && SkeletonRenderer.strokeScale(for: CGSize(width: 2160, height: 3840)) == 2
          && SkeletonRenderer.strokeScale(for: CGSize(width: 120, height: 160)) == 0.25,
          "粗細照短邊的比例算；再小的影片，線也至少有 1 像素")
    if let plain = SkeletonRenderer.render(nil, onto: greyBuffer(half), outputSize: half) {
        check(isGrey(rgb(plain, 0.5, 0.25)) && isGrey(rgb(plain, 0.2, 0.25)), "沒有人的畫面不畫任何東西")
    } else { check(false, "沒有人的畫面也畫得出來") }
}
