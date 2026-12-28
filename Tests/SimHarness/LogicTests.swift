import SwiftUI

// MARK: - ExportTimeline

func testTimeline() {
    print("▶︎ 時間軸對應（純邏輯）")
    let clean = (0...90).map { 100.0 + Double($0) / 30.0 }
    check(ExportTimeline.sourceIndices(timestamps: clean, fps: 30) == Array(0...90), "不掉幀時一對一輸出，不重複不遺漏")

    var jitter: [Double] = []
    for i in 0...90 {
        let offset: Double = (i % 2 == 0) ? 0.006 : -0.006
        jitter.append(100.0 + Double(i) / 30.0 + offset)
    }
    let jittered = ExportTimeline.sourceIndices(timestamps: jitter, fps: 30)
    check(jittered == Array(0...90), "時間戳有 ±6ms 抖動仍一對一")

    let gap = [0.0, 1.0 / 30, 2.0 / 30, 1.0, 1.0 + 1.0 / 30]
    let g = ExportTimeline.sourceIndices(timestamps: gap, fps: 30)
    check(g.count == 32, "中間缺 0.9 秒時輸出仍為 32 格（實得 \(g.count)）")
    check(g[2] == 2 && g[29] == 2 && g[30] == 3 && g[31] == 4, "缺幀區間停留在前一張，之後恢復正常")

    let fast = (0...120).map { Double($0) / 60.0 }
    let f = ExportTimeline.sourceIndices(timestamps: fast, fps: 30)
    check(f.count == 61 && f[1] == 2 && f[60] == 120, "相機實際給 60fps 但設定 30fps 時自動取一半")

    check(ExportTimeline.sourceIndices(timestamps: [], fps: 30).isEmpty, "空輸入回傳空")
    check(ExportTimeline.sourceIndices(timestamps: [5.0], fps: 30) == [0], "只有一幀時輸出一格")
    check(ExportTimeline.sourceIndices(timestamps: [0, 100_000], fps: 30).count == 30 * 60, "異常時間戳不會產生超長影片（上限 60 秒）")
    check(zip(jittered, jittered.dropFirst()).allSatisfy { $0 <= $1 }, "輸出順序永遠不會倒退")
}

// MARK: - CaptureFormatPicker

private func f(_ w: Int, _ h: Int, _ maxFPS: Double, eightBit: Bool = true) -> CaptureFormatCandidate {
    CaptureFormatCandidate(width: w, height: h, minFrameRate: 1, maxFrameRate: maxFPS, is8Bit: eightBit)
}

func testFormatPicker() {
    print("▶︎ 相機格式選擇（純邏輯）")
    // Shaped like a recent iPhone's back wide camera (ascending resolution, 4K last)
    let backPro: [CaptureFormatCandidate] = [
        f(192, 144, 30), f(640, 480, 30), f(1280, 720, 30), f(1280, 720, 60), f(1280, 720, 240),
        f(1920, 1080, 30), f(1920, 1080, 60), f(1920, 1080, 60, eightBit: false),
        f(1920, 1080, 120), f(1920, 1080, 240),
        f(3840, 2160, 30), f(3840, 2160, 60), f(3840, 2160, 120), f(4032, 3024, 30),
    ]
    // What the ORIGINAL code did: last format whose max rate >= fps
    let old60 = backPro.lastIndex { $0.maxFrameRate >= 60 }!
    print("    （舊邏輯在 60fps 會選到 \(backPro[old60].width)x\(backPro[old60].height)）")

    var r = CaptureFormatPicker.resolve(requestedFPS: 60, formats: backPro)
    check(r.fps == 60 && r.index == 6, "60fps 選 1920x1080@60 的 8-bit 格式，不選 4K")
    r = CaptureFormatPicker.resolve(requestedFPS: 120, formats: backPro)
    check(r.fps == 120 && r.index == 8, "120fps 選 1920x1080@120，不選 4K120")
    r = CaptureFormatPicker.resolve(requestedFPS: 30, formats: backPro)
    check(r.fps == 30 && r.index == nil, "30fps 沿用系統預設格式")

    let front: [CaptureFormatCandidate] = [f(640, 480, 30), f(1280, 720, 60), f(1920, 1080, 30), f(1920, 1080, 60), f(3840, 2160, 60)]
    r = CaptureFormatPicker.resolve(requestedFPS: 120, formats: front)
    check(r.fps == 60 && r.index == 3, "前鏡頭不支援 120fps → 自動降為 1080p60（原本會當機）")

    let old: [CaptureFormatCandidate] = [f(1280, 720, 30), f(1280, 720, 120), f(1920, 1080, 30), f(1920, 1080, 60)]
    r = CaptureFormatPicker.resolve(requestedFPS: 120, formats: old)
    check(r.fps == 120 && r.index == 1, "舊機型只有 720p 支援 120fps → 用 720p120")

    let basic: [CaptureFormatCandidate] = [f(1280, 720, 30), f(1920, 1080, 30)]
    r = CaptureFormatPicker.resolve(requestedFPS: 120, formats: basic)
    check(r.fps == 30 && r.index == nil, "完全不支援高幀率 → 降為 30fps")
    r = CaptureFormatPicker.resolve(requestedFPS: 60, formats: [])
    check(r.fps == 30 && r.index == nil, "沒有任何格式資訊時不當機，回到 30fps")

    let tiny: [CaptureFormatCandidate] = [f(192, 144, 120), f(1920, 1080, 30)]
    check(CaptureFormatPicker.resolve(requestedFPS: 120, formats: tiny).fps == 30, "不會為了高幀率選超低解析度")
    let hdrOnly: [CaptureFormatCandidate] = [f(1920, 1080, 30), f(1920, 1080, 60, eightBit: false)]
    check(CaptureFormatPicker.resolve(requestedFPS: 60, formats: hdrOnly).index == 1, "只有 10-bit 格式時仍可使用")
    check(!f(1920, 1080, 60).supports(fps: 120) && f(1920, 1080, 120).supports(fps: 120), "幀率支援判斷正確")

    // What the settings page offers.
    check(CaptureFormatPicker.offeredRates(cameras: [backPro, front]) == [30, 60, 120]
          && CaptureFormatPicker.offeredRates(cameras: [front]) == [30, 60]
          && CaptureFormatPicker.offeredRates(cameras: [basic, tiny]) == [30], "設定頁只列出這台裝置的鏡頭真的做得到的幀率")
    check(CaptureFormatPicker.offeredRates(cameras: [basic, backPro]) == [30, 60, 120], "其中一個鏡頭做得到就列出來")
    check(CaptureFormatPicker.offeredRates(cameras: [[], []]) == [30, 60, 120]
          && CaptureFormatPicker.offeredRates(cameras: [front, []]) == [30, 60], "不知道鏡頭能力時全部列出，不會空白")
    check([30, 60, 120].map(CaptureFormatPicker.longestDelay) == [30, 30, 20], "最長延遲不超過緩衝能保留的秒數")
}

// MARK: - FrameBuffer

func testFrameBuffer() {
    print("▶︎ 緩衝區（純邏輯）")
    let buf = FrameBuffer()
    buf.configure(maxDuration: 35, fps: 30)
    let now = CaptureClock.now
    for i in 0..<1200 {   // 40 seconds of 30fps frames ending "now"
        buf.append(TimestampedFrame(jpegData: Data([UInt8(i % 255)]), timestamp: now - 40 + Double(i) / 30.0))
    }
    check(buf.count <= 35 * 30 + 31 && buf.count >= 35 * 30 - 1, "只保留約 35 秒（實得 \(buf.count) 幀）")
    check(abs(buf.duration - 35) < 1.2, "緩衝長度回報約 35 秒（實得 \(String(format: "%.2f", buf.duration))）")
    let found = buf.findFrame(nearTimestamp: now - 10)
    check(found != nil && abs(found!.timestamp - (now - 10)) < 0.02, "可找到 10 秒前的畫面")
    check(buf.findFrame(nearTimestamp: now - 30) != nil, "可找到 30 秒前的畫面")
    check(buf.findFrame(nearTimestamp: now - 50) == nil, "超出緩衝範圍時回傳 nil")
    let recent = buf.frames(since: now - 5)
    check(abs(Double(recent.count) - 5 * 30) <= 2, "取最近 5 秒得到約 150 幀（實得 \(recent.count)）")
    buf.trimToLastSeconds(15)
    check(abs(buf.duration - 15) < 1.0, "記憶體警告後縮到 15 秒")
    buf.clear()
    check(buf.count == 0 && buf.duration == 0, "清空後為 0")

    let hi = FrameBuffer(); hi.configure(maxDuration: 20, fps: 120)
    let t = CaptureClock.now
    for i in 0..<(120 * 25) { hi.append(TimestampedFrame(jpegData: Data(), timestamp: t - 25 + Double(i) / 120.0)) }
    check(abs(hi.duration - 20) < 0.5, "120fps 只保留約 20 秒（實得 \(String(format: "%.2f", hi.duration))）")
    check(hi.findFrame(nearTimestamp: t - 20) != nil, "120fps 時 20 秒前的畫面找得到")
}

// MARK: - Appearance

@MainActor
func testAppearance() {
    print("▶︎ 外觀設定（淺色、深色、跟隨系統）")
    let name = "test.appearance"
    let saved = UserDefaults(suiteName: name)!
    saved.removePersistentDomain(forName: name)
    /// What the app finds when it opens.
    func found() -> Appearance { AppStorage(wrappedValue: AppSettings.appearance, AppSettings.Key.appearance, store: saved).wrappedValue }

    check(found() == .light, "沒有選過的時候是淺色")
    // The words are saved on the user's phone: they must never change.
    let words = ["light", "dark", "system"]
    let read = words.map { word in saved.set(word, forKey: "appearance"); return found() }
    check(read == [.light, .dark, .system] && Appearance.allCases.map(\.rawValue) == words, "以前存下來的選擇讀得回來")
    saved.set("sepia", forKey: "appearance")
    check(found() == .light, "看不懂的內容當作沒有選過")
    check(Appearance.allCases.map(\.name) == ["淺色", "深色", "跟隨系統"]
          && Appearance.allCases.map(\.interfaceStyle) == [.light, .dark, .unspecified], "三個選項各自對到淺色、深色、手機的設定")
    saved.removePersistentDomain(forName: name)
}
