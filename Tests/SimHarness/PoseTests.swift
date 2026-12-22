import Foundation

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
