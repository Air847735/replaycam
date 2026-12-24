import UIKit

/// The film strip with two handles: where things sit, what a finger takes hold of,
/// and the rules for the chosen stretch.
func testRangeStrip() {
    print("\n— 範圍選取列：位置換算、手指抓到哪裡、範圍的規則 —")

    // ── Positions: a 332 pt strip = two 16 pt handles + 300 pt of pictures for 30 s ──
    let strip = RangeStripLayout(width: 332, duration: 30)
    check(strip.trackWidth == 300, "畫面的寬度＝整條寬度減掉左右兩個把手")
    check(strip.x(of: 0) == 16 && strip.x(of: 15) == 166 && strip.x(of: 30) == 316, "時間換成位置：頭、中間、尾")
    check(strip.time(atX: 16) == 0 && strip.time(atX: 166) == 15 && strip.time(atX: 316) == 30, "位置換回時間")
    check(strip.x(of: -5) == 16 && strip.x(of: 99) == 316 && strip.time(atX: -50) == 0 && strip.time(atX: 999) == 30,
          "超出頭尾時停在頭尾")
    let none = RangeStripLayout(width: 0, duration: 0)
    check(none.trackWidth == 0 && none.x(of: 3) == 16 && none.time(atX: 100) == 0, "寬度或長度是 0 時不會當機")

    // ── What the finger takes hold of (chosen: 10…20 s = x 116…216) ──
    let range = 10.0...20.0
    check(strip.part(atX: 110, range: range) == .start && strip.part(atX: 125, range: range) == .start,
          "按在左把手上（含內側一點點）：抓到開頭")
    check(strip.part(atX: 222, range: range) == .end && strip.part(atX: 207, range: range) == .end,
          "按在右把手上（含內側一點點）：抓到結尾")
    check(strip.part(atX: 166, range: range) == .playhead, "按在範圍中間：移動播放位置")
    check(strip.part(atX: 0, range: range) == .start && strip.part(atX: 332, range: range) == .end,
          "按在範圍外面：抓到那一邊的把手，沒有按了沒反應的地方")
    let short = 10.0...11.0   // 10 pt wide
    check(strip.part(atX: 121, range: short) == .playhead && strip.part(atX: 117, range: short) == .start
          && strip.part(atX: 125, range: short) == .end, "範圍很短時，中間仍然留給播放位置")

    // ── Dragging ──
    let offCentre = RangeStripDrag(touchX: 108, range: range, layout: strip)
    check(offCentre.part == .start && abs(offCentre.time(atX: 108, layout: strip) - 10) < 1e-9
          && abs(offCentre.time(atX: 58, layout: strip) - 5) < 1e-9, "抓在把手旁邊一點時不會跳動，之後跟著手指走")
    let far = RangeStripDrag(touchX: 300, range: range, layout: strip)
    check(far.part == .end && abs(far.time(atX: 300, layout: strip) - 28.4) < 1e-9, "按在離把手很遠的地方：把手直接移到手指下")
    let scrub = RangeStripDrag(touchX: 150, range: range, layout: strip)
    check(scrub.part == .playhead && abs(scrub.time(atX: 150, layout: strip) - 13.4) < 1e-9, "播放位置直接跳到手指下")

    // ── The chosen stretch ──
    typealias R = RangeRules
    let all = 0.0...30.0
    check(R.moving(.start, of: range, to: 5, limits: all, minimum: 1) == 5...20
          && R.moving(.end, of: range, to: 25, limits: all, minimum: 1) == 10...25, "移動把手只改那一邊")
    check(R.moving(.start, of: range, to: 19.8, limits: all, minimum: 1) == 19...20
          && R.moving(.end, of: range, to: 3, limits: all, minimum: 1) == 10...11, "兩個把手至少隔 1 秒，不會交叉")
    check(R.moving(.start, of: range, to: -4, limits: 2...28, minimum: 1) == 2...20
          && R.moving(.end, of: range, to: 40, limits: 2...28, minimum: 1) == 10...28, "不能選到沒有畫面的地方")
    check(R.moving(.playhead, of: range, to: 25, limits: all, minimum: 1) == range, "移動播放位置不改範圍")
    check(R.moving(.start, of: 0...0.5, to: 0.2, limits: 0...0.5, minimum: 1) == 0...0.5, "影片比最短長度還短時，範圍就是整支")

    check(R.starting(at: 5, length: 8, limits: all, minimum: 1) == 5...13, "從某一點開始選 8 秒")
    check(R.starting(at: 26, length: 8, limits: all, minimum: 1) == 26...30, "後面不夠 8 秒時選到結尾")
    check(R.starting(at: 29.9, length: 8, limits: all, minimum: 1) == 29...30, "很靠近結尾時仍有最短長度")
    check(R.starting(at: -3, length: 8, limits: 2...28, minimum: 1) == 2...10, "早於第一張畫面時從第一張開始")

    // ── Playback going round inside the range ──
    check(R.advanced(12, by: 0.5, rate: 1, in: range) == 12.5 && R.advanced(12, by: 0.5, rate: 0.25, in: range) == 12.125,
          "播放位置依速度前進：1× 走 0.5 秒，¼× 走 0.125 秒")
    check(R.advanced(19.9, by: 0.2, rate: 1, in: range) == 10 && R.advanced(20, by: 0, rate: 1, in: range) == 10,
          "播到結尾就從範圍開頭重來")
    check(R.advanced(3, by: 0.1, rate: 1, in: range) == 10 && R.advanced(12, by: -5, rate: 1, in: range) == 12,
          "位置在範圍外時回到開頭；時間不會倒退")
    check(R.positionToCheckEnd(of: range) == 18.5 && R.positionToCheckEnd(of: short) == 10,
          "拉完結尾後從結尾前 1.5 秒播，看得到怎麼結束")

    // ── Speeds ──
    check(PlaybackSpeed.allCases.map(\.title) == ["¼×", "½×", "1×"] && PlaybackSpeed.allCases.map(\.rate) == [0.25, 0.5, 1],
          "三種速度：¼×、½×、1×")
}

/// What an instant replay shows and opens with.
func testReplayMath() {
    print("\n— 即時回放的規則：有多少可以看、一開始選哪一段、哪一張畫面 —")
    typealias M = ReplayMath

    check(!M.canReplay(bufferDuration: 0) && !M.canReplay(bufferDuration: 1.4) && M.canReplay(bufferDuration: 1.5),
          "累積滿 1.5 秒才可以回放")
    check(M.limits(window: 35, footage: 12) == 23...35 && M.limits(window: 35, footage: 35) == 0...35
          && M.limits(window: 35, footage: 36) == 0...35, "右邊是現在；還沒累積到的部分在左邊，不能選")

    // The last 8 s seen on the delayed picture.
    check(M.suggestedRange(limits: 0...35, delay: 5) == 22...30, "一開始選的是剛剛在延遲畫面上看到的最後 8 秒")
    check(M.suggestedRange(limits: 0...35, delay: 30) == 0...5, "延遲很長時，從最舊的畫面開始")
    check(M.suggestedRange(limits: 31...35, delay: 5) == 31...35 && M.suggestedRange(limits: 30...35, delay: 4.5) == 30...35,
          "累積的還不夠延遲秒數時，選全部")
    check(M.suggestedRange(limits: 0...35, delay: 0) == 27...35, "延遲是 0 時就是最近 8 秒")

    let frames = [1.0, 2.0, 3.0, 4.5].map { TimestampedFrame(jpegData: Data(), timestamp: $0) }
    check(M.frameIndex(nearest: 0, in: frames) == 0 && M.frameIndex(nearest: 9, in: frames) == 3, "早於第一張、晚於最後一張：停在頭尾")
    check(M.frameIndex(nearest: 2.4, in: frames) == 1 && M.frameIndex(nearest: 2.6, in: frames) == 2
          && M.frameIndex(nearest: 3.0, in: frames) == 2, "顯示時間最接近的那一張")
    check(M.frameIndex(nearest: 1, in: []) == nil, "沒有畫面時沒有結果")
}

/// A replay player on synthetic footage: a bar whose position tells the capture time.
@MainActor
func testReplayPlayer() async {
    print("\n— 即時回放：播放、選範圍、逐格、存哪些畫面 —")
    let small = CGSize(width: 270, height: 480)
    // 12 s at 10 frames a second, captured from 1000 to 1012 on the host clock.
    let start = 1000.0
    let frames = (0...120).map { i -> TimestampedFrame in
        let time = start + Double(i) / 10
        let progress = time.truncatingRemainder(dividingBy: barPeriod) / barPeriod
        return TimestampedFrame(jpegData: makeFrameJPEG(progress: progress, size: small), timestamp: time)
    }
    /// Capture time (mod 8 s) read back from the picture on screen.
    func shownTime(_ player: ReplayPlayer) -> Double? {
        player.picture.flatMap { image -> Double? in
            guard let cg = image.cgImage else { return nil }
            var row = [UInt8](repeating: 0, count: 270 * 4)
            let ctx = CGContext(data: &row, width: 270, height: 1, bitsPerComponent: 8, bytesPerRow: 270 * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 270, height: 1))
            let bright = (0..<270).filter { row[$0 * 4] > 128 }
            guard !bright.isEmpty else { return nil }
            return (Double(bright.reduce(0, +)) / Double(bright.count) + 0.5 - 20) / 230 * barPeriod
        }
    }
    func settle() async {
        for _ in 0..<100 {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
    func near(_ a: Double?, _ b: Double, _ tolerance: Double = 0.07) -> Bool { a.map { abs(wrappedDiff($0, b)) < tolerance } ?? false }

    // ── Too little to replay ──
    check(ReplayPlayer(frames: [], window: 35, delay: 3) == nil
          && ReplayPlayer(frames: Array(frames[0..<5]), window: 35, delay: 3) == nil, "畫面不到 1 秒時不開啟回放")

    // ── What it opens with: 12 s collected in a 35 s buffer, delay 3 s ──
    guard let player = ReplayPlayer(frames: frames, window: 35, delay: 3) else { check(false, "應該可以開啟回放"); return }
    check(player.duration == 35 && abs(player.limits.lowerBound - 23) < 1e-6 && player.limits.upperBound == 35,
          "整條代表 35 秒，累積到的 12 秒在右邊")
    check(abs(player.range.lowerBound - 24) < 1e-6 && abs(player.range.upperBound - 32) < 1e-6,
          "一開始選的是延遲畫面剛播過的 8 秒")
    check(player.position == player.range.lowerBound && !player.isPlaying && player.speed == .normal && player.picture == nil,
          "停在範圍的開頭，還沒播放")

    // ── Playing ──
    player.play()
    await settle()
    check(player.isPlaying && near(shownTime(player), start + 1), "播放後畫面就是範圍開頭那一刻（\(shownTime(player).map { String(format: "%.2f", $0) } ?? "無")）")
    for _ in 0..<20 { player.tick(elapsed: 0.1) }
    await settle()
    check(abs(player.position - 26) < 1e-6 && near(shownTime(player), start + 3), "播 2 秒後，位置與畫面都前進 2 秒")
    player.speed = .quarter
    for _ in 0..<20 { player.tick(elapsed: 0.1) }
    check(abs(player.position - 26.5) < 1e-6, "¼× 時同樣 2 秒只前進 0.5 秒")
    player.speed = .normal
    for _ in 0..<56 { player.tick(elapsed: 0.1) }
    check(player.position < 24.2, "播到範圍結尾後從開頭重來")
    let before = player.position
    player.tick(elapsed: 30)
    check(player.position - before < 0.05, "App 停住一陣子再回來時，不會一下子跳很遠")

    player.pause()
    let paused = player.position
    player.tick(elapsed: 0.1)
    check(player.position == paused && !player.isPlaying, "暫停時不前進")
    player.togglePlayback()
    check(player.isPlaying, "播放鍵可以切換")

    // ── Frame by frame ──
    player.step(by: 1)
    let one = player.position
    check(!player.isPlaying, "逐格時先暫停")
    player.step(by: 1)
    check(abs(player.position - one - 0.1) < 1e-6, "往後一格＝下一張畫面")
    player.step(by: -2)
    check(abs(player.position - one + 0.1) < 1e-6 || player.position == player.range.lowerBound, "往前兩格")
    player.step(by: -500)
    check(abs(player.position - 24) < 0.051, "往前不會超出範圍的開頭")
    player.step(by: 500)
    check(abs(player.position - 32) < 0.051, "往後不會超出範圍的結尾")

    // ── Handles ──
    player.play()
    player.beginDrag(.start)
    check(!player.isPlaying, "手指按住時先停下來")
    player.drag(.start, to: 28)
    await settle()
    check(player.range.lowerBound == 28 && player.position == 28 && near(shownTime(player), start + 5), "拉開頭時，畫面顯示新的開頭")
    player.drag(.start, to: 10)
    check(abs(player.range.lowerBound - 23) < 1e-6, "開頭拉不到沒有畫面的地方")
    player.drag(.start, to: 28)
    player.endDrag(.start)
    check(player.isPlaying && player.position == 28, "放開後從新的開頭繼續播")
    player.beginDrag(.end)
    player.drag(.end, to: 31)
    await settle()
    check(player.range == 28...31 && player.position == 31 && near(shownTime(player), start + 8), "拉結尾時，畫面顯示新的結尾")
    player.endDrag(.end)
    check(player.isPlaying && player.position == 29.5, "放開後從結尾前 1.5 秒播")
    player.beginDrag(.playhead)
    player.drag(.playhead, to: 40)
    check(player.position == 31 && player.range == 28...31, "移動播放位置時不會離開範圍，範圍也不變")
    player.endDrag(.playhead)
    player.pause()
    player.beginDrag(.end); player.drag(.end, to: 30); player.endDrag(.end)
    check(!player.isPlaying && player.position == 30, "本來是暫停的，放開後仍是暫停")

    // ── What is saved ──
    let chosen = player.chosenFrames.map(\.timestamp)
    check(chosen.count == 21 && abs(chosen.first! - (start + 5)) < 1e-6 && abs(chosen.last! - (start + 7)) < 1e-6,
          "儲存的就是選的那一段：第 5 到第 7 秒、21 張（實得 \(chosen.count) 張）")
    player.select(from: 25)
    check(player.range == 25...33 && player.position == 25, "在底片上按一下：從那裡開始選 8 秒")

    // ── Asking for frames faster than they can be decoded ends with the last one ──
    player.pause()
    for time in stride(from: 25.0, through: 33.0, by: 0.05) { player.drag(.playhead, to: time) }
    await settle()
    check(near(shownTime(player), start + 10) && player.shownIndex == 100, "快速拖曳後，停下來的畫面是最後指到的那一張")

    // ── Only the newest part of an over-full buffer ──
    let cut = ReplayPlayer(frames: frames, window: 5, delay: 0)
    check(cut?.frames.count == 51 && cut?.limits == 0...5, "超過緩衝長度的舊畫面不放進回放")

    // ── The pictures on the strip ──
    let icon = UIImage()
    let strip = [998.0, 1001.0, 1004.0, 1010.0].map { (time: $0, image: icon) }
    let withStrip = ReplayPlayer(frames: frames, window: 35, delay: 3, strip: strip)?.stripPictures ?? []
    check(withStrip.count == 4 && abs(withStrip[0].start - 23) < 1e-6 && abs(withStrip[0].end - 24) < 1e-6
          && abs(withStrip[1].start - 24) < 1e-6 && abs(withStrip[3].end - 35) < 1e-6,
          "底片上的小圖：每一張代表到下一張為止，最後一張到現在，沒有畫面的部分不顯示")

    // ── The live strip's own list ──
    let live = LiveFilmstrip()
    for time in stride(from: 0.0, through: 60, by: 3) { live.add(icon, at: time, window: 35) }
    check(live.pictures.first?.time == 24 && live.pictures.last?.time == 60 && live.pictures.count == 13,
          "拍攝中的底片：離開範圍的小圖會丟掉，還露出一部分的留著")
    live.footageStart = 30
    live.clear()
    check(live.pictures.isEmpty && live.footageStart == nil, "清空後什麼都沒有")
}
