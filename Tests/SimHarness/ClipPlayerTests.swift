import AVFoundation
import UIKit

// The clip player (looping, choosing a stretch, going picture by picture) and saving a
// stretch as a new clip. The test videos have a number painted into every picture, so it
// can be told exactly which ones are shown or saved.

/// Paints `number` (0–255) as eight upright bars, white for 1 and black for 0.
private func paint(number: Int, _ ctx: CGContext, _ size: CGSize) {
    ctx.setFillColor(UIColor.black.cgColor)
    ctx.fill(CGRect(origin: .zero, size: size))
    ctx.setFillColor(UIColor.white.cgColor)
    let bar = size.width / 8
    for bit in 0..<8 where number & (1 << bit) != 0 {
        ctx.fill(CGRect(x: CGFloat(bit) * bar, y: 0, width: bar, height: size.height))
    }
}

/// Reads the number back.
private func paintedNumber(in buffer: CVPixelBuffer) -> Int {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else { return -1 }
    let width = CVPixelBufferGetWidth(buffer), row = CVPixelBufferGetHeight(buffer) / 2 * CVPixelBufferGetBytesPerRow(buffer)
    return (0..<8).reduce(0) { sum, bit in
        let x = (2 * bit + 1) * width / 16
        return base[row + 4 * x + 1] > 128 ? sum | (1 << bit) : sum
    }
}

private let bgra = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]

private func makeNumberedVideo(at url: URL, seconds: Double, fps: Double, fileType: AVFileType = .mp4,
                               transform: CGAffineTransform = .identity) async throws {
    let count = Int((seconds * fps).rounded())
    try await makeTestVideo(at: url, size: CGSize(width: 320, height: 240), frameTimes: (0..<count).map { Double($0) / fps },
                            endTime: seconds, fileType: fileType, transform: transform) { index, ctx, size in
        paint(number: index % 256, ctx, size)
    }
}

/// Every picture of a video file: when it is shown, and its number.
private func numberedPictures(of url: URL) async throws -> [(time: Double, number: Int)] {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else { return [] }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: bgra)
    reader.add(output)
    reader.startReading()
    var result: [(Double, Int)] = []
    while let sample = output.copyNextSampleBuffer() {
        guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
        result.append((CMSampleBufferGetPresentationTimeStamp(sample).seconds, paintedNumber(in: buffer)))
    }
    return result
}

/// Which picture a player has on screen.
@MainActor
private final class ShownPicture {
    private let output = AVPlayerItemVideoOutput(pixelBufferAttributes: bgra)
    private let player: AVPlayer
    private var last = -1

    init(_ player: AVPlayer) {
        self.player = player
        player.currentItem?.add(output)
    }

    var number: Int {
        if let buffer = output.copyPixelBuffer(forItemTime: player.currentTime(), itemTimeForDisplay: nil) {
            last = paintedNumber(in: buffer)
        }
        return last
    }

    /// Waits until the picture with this number is on screen.
    func becomes(_ wanted: Int, within seconds: Double = 1.5) async -> Bool {
        let end = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < end {
            if number == wanted { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }
}

@MainActor
private func wait(upTo seconds: Double, until condition: () -> Bool) async {
    let end = CACurrentMediaTime() + seconds
    while CACurrentMediaTime() < end, !condition() { try? await Task.sleep(for: .milliseconds(10)) }
}

/// When a video may play while the skeleton analysis is still going through it.
func testReadyFootage() {
    print("\n— 邊分析邊播放：什麼時候開始播 —")
    typealias Outcome = (begins: Double, waits: Int, isAhead: Bool)

    /// An analysis of ten pictures per second of video, and a player that follows it by the
    /// rule. `pace`: how many seconds of video get analysed in a second.
    func watch(_ seconds: Double, speed: Double = 1, pace: (_ moment: Double, _ isPlaying: Bool) -> Double) -> Outcome {
        var ready = ReadyFootage(), clock = 0.0, analysed = 0.0, pictures = 0
        var position = 0.0, isPlaying = false, outcome: Outcome = (-1, 0, false)
        let tick = 1.0 / 240
        while position < seconds, clock < 600 {
            analysed = min(seconds, analysed + pace(analysed, isPlaying) * tick)
            while Double(pictures) / 10 <= min(seconds, analysed + 1e-9) {
                ready.reach(Double(pictures) / 10, at: clock)
                pictures += 1
            }
            if isPlaying {
                position += speed * tick
                if position > ready.until + 2 * tick, ready.until < seconds { outcome.isAhead = true }
                if position >= ready.until, ready.until < seconds { isPlaying = false; outcome.waits += 1 }
            } else if ready.lasts(from: position, to: seconds, at: speed) {
                isPlaying = true
                if outcome.begins < 0 { outcome.begins = clock }
            }
            clock += tick
        }
        return outcome
    }
    func says(_ outcome: Outcome) -> String { "等 \(String(format: "%.1f", outcome.begins)) 秒開始，中途停 \(outcome.waits) 次" }

    let fast = watch(10) { _, _ in 3 }
    check(fast.begins > 0 && fast.begins < 0.2 && fast.waits == 0 && !fast.isAhead, "分析比播放快三倍：幾乎馬上開始播，一路不停（\(says(fast))）")
    let equal = watch(10) { _, isPlaying in isPlaying ? 0.85 : 1 }
    check((1...2.5).contains(equal.begins) && equal.waits == 0, "分析和播放差不多快，播放時分析還會再慢一點：先等一下，之後一路不停（\(says(equal))）")
    let slow = watch(10) { _, _ in 0.5 }
    check((10...13).contains(slow.begins) && slow.waits == 0, "分析只有播放的一半快：等到能一口氣播完才開始，比等全部分析完（20 秒）早（\(says(slow))）")
    let tired = watch(10) { moment, _ in moment < 3 ? 2 : 0.3 }
    check(tired.begins < 0.5 && tired.waits == 1 && !tired.isAhead, "分析中途突然變慢：停下來等一次，不會播到沒有骨架的地方（\(says(tired))）")
    let slowMotion = watch(10, speed: 0.25) { _, _ in 0.5 }
    check(slowMotion.begins < 1 && slowMotion.waits == 0, "慢動作播放：分析慢也幾乎不用等（\(says(slowMotion))）")

    var ready = ReadyFootage()
    check(!ready.lasts(from: 0, to: 10, at: 1), "什麼都還沒分析：不播")
    for index in 0...30 { ready.reach(Double(index) / 10, at: Double(index) * 0.4) }
    check(ready.until == 3 && abs(ready.pace - 0.25) < 1e-9 && ready.lasts(from: 1, to: 2.5, at: 1) && !ready.lasts(from: 1, to: 9, at: 1),
          "選的那一段已經分析過：馬上能播，不管後面還有多少")
    check(!ready.lasts(from: 5, to: 5.5, at: 1), "跳到還沒分析的地方：等分析走到那裡")
}

@MainActor
func testClipPlayer() async {
    print("\n— 播放器：播放、選一段、逐格 —")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ClipPlayerTests", isDirectory: true)
    try? FileManager.default.removeItem(at: folder)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("replay_1.mp4")
    do { try await makeNumberedVideo(at: url, seconds: 4, fps: 30) } catch { check(false, "寫不出測試影片：\(error)"); return }

    let playback = ClipPlayer(url: url)
    playback.start()
    await wait(upTo: 3) { playback.position > 0.1 }
    check(abs(playback.duration - 4) < 0.01 && playback.videoSize == CGSize(width: 320, height: 240) && !playback.isUnreadable,
          "讀出影片的長度與尺寸（實際 \(playback.duration) 秒、\(playback.videoSize ?? .zero)）")
    check(playback.isPlaying && playback.isWholeClip && playback.range == 0...playback.duration, "打開就開始播，範圍是整支影片")

    // ── Speed ──
    func progress(over seconds: Double) async -> Double {
        let from = playback.position, start = CACurrentMediaTime()
        try? await Task.sleep(for: .seconds(seconds))
        return (playback.position - from) / (CACurrentMediaTime() - start)
    }
    let normal = await progress(over: 0.6)
    playback.speed = .quarter
    try? await Task.sleep(for: .milliseconds(100))
    let slow = await progress(over: 0.8)
    check(abs(normal - 1) < 0.15 && abs(slow - 0.25) < 0.08,
          "播放中換速度馬上生效（1×：\(String(format: "%.2f", normal))，¼×：\(String(format: "%.2f", slow))）")
    playback.speed = .normal

    // ── Going round inside a stretch ──
    func pull(_ part: RangeStripPart, to time: Double) {
        playback.beginDrag(part); playback.drag(part, to: time); playback.endDrag(part)
    }
    let shown = ShownPicture(playback.player)
    pull(.start, to: 1); pull(.end, to: 1.6)
    check(playback.range == 1...1.6 && !playback.isWholeClip && playback.isPlaying, "拉兩側把手選一段，放開後繼續播")
    try? await Task.sleep(for: .milliseconds(150))
    var positions: [Double] = [], numbers: Set<Int> = []
    let end = CACurrentMediaTime() + 2.2
    while CACurrentMediaTime() < end {
        positions.append(playback.position); numbers.insert(shown.number)
        try? await Task.sleep(for: .milliseconds(8))
    }
    let rounds = zip(positions, positions.dropFirst()).filter { $1 < $0 - 0.3 }.count
    check(rounds >= 2 && positions.allSatisfy { $0 >= 0.999 && $0 <= 1.601 },
          "只在選的那一段裡循環（2.2 秒內繞了 \(rounds) 次，位置 \(positions.min() ?? -1)–\(positions.max() ?? -1)）")
    check((numbers.min() ?? 0) >= 30 && (numbers.max() ?? 999) <= 48 && numbers.count > 12,
          "畫面也只出現那一段的（第 \(numbers.min() ?? -1)–\(numbers.max() ?? -1) 格）")

    // ── The picture follows the finger; picture by picture ──
    playback.pause()
    playback.beginDrag(.playhead)
    for time in stride(from: 1.05, through: 1.35, by: 0.01) { playback.drag(.playhead, to: time) }
    playback.endDrag(.playhead)
    var isRight = await shown.becomes(40)
    check(isRight, "手指停在 1.35 秒，畫面就是第 40 格（實際第 \(shown.number) 格）")
    check(!playback.isPlaying, "原本暫停，放開後還是暫停")
    var steps: [Bool] = []
    for wanted in [41, 42, 43] { playback.step(by: 1); steps.append(await shown.becomes(wanted)) }
    for wanted in [42, 41] { playback.step(by: -1); steps.append(await shown.becomes(wanted)) }
    check(steps.allSatisfy { $0 }, "往後三格、往前兩格，每次剛好一格（\(steps)）")
    for _ in 0..<12 { playback.step(by: 1) }
    try? await Task.sleep(for: .milliseconds(200))
    check(playback.position <= 1.6 && playback.position > 1.55, "逐格走到底就停在選的那一段的結尾（實際 \(playback.position)）")
    playback.play()
    try? await Task.sleep(for: .milliseconds(120))
    check(playback.position >= 1 && playback.position < 1.4, "停在結尾時按播放，從那一段的開頭重播（實際 \(playback.position)）")

    // ── Handles ──
    pull(.start, to: 3)
    check(abs(playback.range.upperBound - playback.range.lowerBound - ClipPlayer.minimumSeconds) < 1e-9,
          "兩個把手不會交叉，最短 \(ClipPlayer.minimumSeconds) 秒")
    playback.pause()
    playback.beginDrag(.end); playback.drag(.end, to: 99); playback.endDrag(.end)
    isRight = await shown.becomes(119)
    check(isRight, "把結尾拉到影片最後，看到最後一格（實際第 \(shown.number) 格）")
    playback.chooseAll()
    check(playback.isWholeClip, "「看全部」回到整支影片")

    // ── Film strip ──
    await wait(upTo: 3) { playback.stripPictures.count == ClipPlayer.stripCount }
    let strip = playback.stripPictures
    check(strip.count == ClipPlayer.stripCount && strip.first?.start == 0 && abs((strip.last?.end ?? 0) - playback.duration) < 1e-6
          && zip(strip, strip.dropFirst()).allSatisfy { abs($0.end - $1.start) < 1e-6 }, "長條上的 \(ClipPlayer.stripCount) 張圖首尾相接，剛好蓋滿整支影片")
    playback.stop()
    check(!playback.isPlaying && playback.player.rate == 0, "關掉播放器就停止播放")
    playback.play()
    try? await Task.sleep(for: .milliseconds(150))
    check(!playback.isPlaying && playback.player.rate == 0, "頁面關掉之後才來的「播放」沒有作用，不會在背景播出聲音")

    // ── While the skeleton analysis is still going through the video ──
    let following = ClipPlayer(url: url)
    var ready = ReadyFootage()
    following.ready = ready
    following.start()
    await wait(upTo: 3) { following.stripPictures.count == ClipPlayer.stripCount }
    check(following.duration > 0 && following.isPlaying && following.isWaiting && following.position == 0 && following.player.rate == 0,
          "骨架分析剛開始：影片和底片條先準備好，停在第一張等")
    var furthest = -9.0      // how far the video ever got ahead of the analysis
    /// The analysis gets on as far as `moment`, about twice as fast as the video plays.
    func analyse(until moment: Double) async {
        while ready.until < moment - 0.001 {
            ready.reach(ready.until + 0.1, at: CACurrentMediaTime())
            following.ready = ready
            try? await Task.sleep(for: .milliseconds(50))
            furthest = max(furthest, following.position - ready.until)
        }
    }
    ready.reach(0, at: CACurrentMediaTime())
    await analyse(until: 1.2)
    let beganEarly = following.position > 0.1 && !following.isWaiting && following.player.rate == 1
    check(beganEarly, "分析跑在前面，影片就開始以正常速度播，不用等分析完（分析到 1.2 秒時播到 \(String(format: "%.2f", following.position)) 秒）")
    await wait(upTo: 2) { following.isWaiting }
    try? await Task.sleep(for: .milliseconds(100))
    check(following.isWaiting && following.isPlaying && following.player.rate == 0 && (1.19...1.26).contains(following.position),
          "分析卡住了：影片播到有骨架的地方就停下來等（停在 \(String(format: "%.2f", following.position)) 秒）")
    await analyse(until: 3)
    await wait(upTo: 2) { following.position > 1.5 }
    check(!following.isWaiting && following.position > 1.5 && furthest < 0.06, "分析又往前走了：自己接著播，從來沒有超過分析（最多 \(String(format: "%.2f", furthest)) 秒）")
    following.beginDrag(.playhead); following.drag(.playhead, to: 3.5); following.endDrag(.playhead)
    let followingShown = ShownPicture(following.player)
    let sawAhead = await followingShown.becomes(105)
    check(sawAhead && following.isWaiting && following.position == 3.5, "拉到還沒分析的地方：看得到那一格，在那裡等（實際第 \(followingShown.number) 格）")
    following.ready = nil
    await wait(upTo: 1) { following.position > 3.6 }
    check(!following.isWaiting && following.position > 3.6, "分析完成：從那裡接著播")
    following.jump(to: 2.5)
    let jumped = await followingShown.becomes(75)
    check(jumped && !following.isPlaying && following.position == 2.5, "跳到某個時間並停住（實際第 \(followingShown.number) 格）")
    following.stop()

    func waitingPlayer() async -> ClipPlayer {
        let player = ClipPlayer(url: url)
        player.ready = ReadyFootage()
        player.start()
        await wait(upTo: 3) { player.isWaiting }
        return player
    }
    let paused = await waitingPlayer(), closed = await waitingPlayer()
    let bothWaited = paused.isWaiting && closed.isWaiting
    paused.togglePlayback()
    closed.stop()
    paused.ready = nil; closed.ready = nil
    try? await Task.sleep(for: .milliseconds(200))
    check(bothWaited && !paused.isPlaying && !paused.isWaiting && paused.position == 0 && paused.player.rate == 0, "等待時按了暫停：分析完也不會自己播起來")
    check(!closed.isPlaying && closed.position == 0 && closed.player.rate == 0, "等待時關掉頁面：影片不會在背景播起來")
    paused.stop()

    // ── Headphones ──
    let early = ClipPlayer(url: url)
    early.start()
    await wait(upTo: 3) { early.position > 0.1 }
    func routeChanged(_ reason: AVAudioSession.RouteChangeReason) async {
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil,
                                        userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
        try? await Task.sleep(for: .milliseconds(50))
    }
    await routeChanged(.newDeviceAvailable)
    let goesOn = early.isPlaying
    await routeChanged(.oldDeviceUnavailable)
    check(goesOn && !early.isPlaying && early.player.rate == 0, "接上耳機照常播；拔掉耳機就停住，按鈕也變回「播放」")
    early.stop()

    // ── 29.97 pictures per second: the times cannot be written exactly ──
    let odd = folder.appendingPathComponent("replay_2.mp4")
    if (try? await makeNumberedVideo(at: odd, seconds: 6, fps: 29.97)) != nil {
        let playback = ClipPlayer(url: odd)
        playback.start()
        await wait(upTo: 3) { playback.duration > 0 }
        playback.pause()
        let shown = ShownPicture(playback.player)
        playback.beginDrag(.playhead); playback.drag(.playhead, to: 5); playback.endDrag(.playhead)
        var good = await shown.becomes(149)
        for wanted in 150...156 { playback.step(by: 1); let ok = await shown.becomes(wanted); good = good && ok }
        check(good, "每秒 29.97 格的影片，逐格也不會漏掉或停住（最後第 \(shown.number) 格）")
        playback.stop()
    } else { check(false, "寫不出 29.97 格的測試影片") }

    // ── 120 pictures per second: the player reports its position only for every second one ──
    let fast = folder.appendingPathComponent("replay_5.mp4")
    if (try? await makeNumberedVideo(at: fast, seconds: 2, fps: 120)) != nil {
        let playback = ClipPlayer(url: fast)
        playback.start()
        await wait(upTo: 3) { playback.position > 0.05 }
        func picture(at time: Double) -> Int { Int((time * 120 + 0.001).rounded(.down)) }
        var steps: [Int] = []
        for pause in [130, 97, 141, 113, 126, 104, 137, 119] {
            playback.play()
            try? await Task.sleep(for: .milliseconds(pause))
            playback.pause()
            try? await Task.sleep(for: .milliseconds(60))       // nobody taps the next button faster
            let stopped = picture(at: playback.player.currentTime().seconds)
            playback.step(by: 1)
            steps.append(picture(at: playback.position) - stopped)
            await wait(upTo: 1) { abs(playback.player.currentTime().seconds - playback.position) < 0.001 }
        }
        check(steps.allSatisfy { $0 == 1 }, "每秒 120 格的影片，播放中按暫停再走一格：剛好是停住那一格的下一格（\(steps)）")
        playback.stop()
    } else { check(false, "寫不出 120 格的測試影片") }

    // ── Very short, and not a video at all ──
    let short = folder.appendingPathComponent("replay_3.mp4")
    if (try? await makeNumberedVideo(at: short, seconds: 0.3, fps: 30)) != nil {
        let playback = ClipPlayer(url: short)
        playback.start()
        await wait(upTo: 3) { playback.duration > 0 }
        playback.beginDrag(.end); playback.drag(.end, to: 0.1); playback.endDrag(.end)
        check(playback.isWholeClip && playback.duration > 0.25, "比最短範圍還短的影片：把手拉不動，照常播放")
        playback.stop()
    } else { check(false, "寫不出很短的測試影片") }
    let broken = folder.appendingPathComponent("replay_4.mp4")
    try? Data("not a video".utf8).write(to: broken)
    let failing = ClipPlayer(url: broken)
    failing.start()
    await wait(upTo: 3) { failing.isUnreadable }
    check(failing.isUnreadable && !failing.isPlaying, "打不開的檔案：說得出來，不會一直轉圈")
    failing.stop()
}

@MainActor
func testClipTrimmer() async {
    print("\n— 播放器：另存一段 —")
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent("ClipTrimmerTests", isDirectory: true)
    let library = folder.appendingPathComponent("Library", isDirectory: true)
    try? fm.removeItem(at: folder)
    try? fm.createDirectory(at: library, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: folder) }
    let recorded = Date(timeIntervalSince1970: 1_780_000_000), now = Date(timeIntervalSince1970: 1_790_000_000)

    func original(_ name: String, seconds: Double = 4, fps: Double = 30, fileType: AVFileType = .mp4,
                  transform: CGAffineTransform = .identity) async throws -> SavedClip {
        let url = library.appendingPathComponent(name)
        try await makeNumberedVideo(at: url, seconds: seconds, fps: fps, fileType: fileType, transform: transform)
        try fm.setAttributes([.creationDate: recorded], ofItemAtPath: url.path)
        return SavedClip(url: url, date: recorded)
    }
    func length(_ url: URL) async -> Double { (try? await AVURLAsset(url: url).load(.duration).seconds) ?? -1 }

    do {
        let clip = try await original("replay_1780000000.mp4")
        let before = try Data(contentsOf: clip.url)

        // ── Exactly the chosen pictures ──
        let part = try await ClipTrimmer.save(1...2.5, of: clip, into: library, now: now)
        var pictures = try await numberedPictures(of: part.url)
        var seconds = await length(part.url)
        check(pictures.map(\.number) == Array(30..<75) && abs(seconds - 1.5) < 0.01,
              "選 1.0–2.5 秒：剛好第 30–74 格，長度 1.5 秒（實際第 \(pictures.first?.number ?? -1)–\(pictures.last?.number ?? -1) 格、\(pictures.count) 格、\(seconds) 秒）")
        check(abs(pictures.first?.time ?? 9) < 0.001
              && zip(pictures, pictures.dropFirst()).allSatisfy { abs($1.time - $0.time - 1.0 / 30) < 0.002 }, "從 0 秒開始，每格間隔不變")
        let odd = try await ClipTrimmer.save(0.51...1.77, of: clip, into: library, now: now)
        pictures = try await numberedPictures(of: odd.url)
        seconds = await length(odd.url)
        check(pictures.first?.number == 15 && pictures.last?.number == 53 && abs(seconds - 1.26) < 0.01
              && abs(pictures.first?.time ?? 9) < 0.001,
              "把手停在兩格中間：頭尾就是把手停住時看到的那一格（實際第 \(pictures.first?.number ?? -1)–\(pictures.last?.number ?? -1) 格、\(seconds) 秒、從 \(pictures.first?.time ?? -1) 秒開始）")

        // The skeleton video of a stretch takes the same pictures.
        for (stretch, numbers) in [(1...2.5, 30..<75), (0.51...1.77, 15..<54), (0...4, 0..<120), (3.4...4, 102..<120)] {
            let video = try await SkeletonVideoExporter.export(url: clip.url, analyses: [], stretch: stretch) { _ in }
            defer { try? fm.removeItem(at: video) }
            pictures = try await numberedPictures(of: video)
            check(pictures.map(\.number) == Array(numbers) && abs(pictures.first?.time ?? 9) < 0.001,
                  "骨架影片選 \(stretch.lowerBound)–\(stretch.upperBound) 秒：和另存的是同樣的畫面（實際第 \(pictures.first?.number ?? -1)–\(pictures.last?.number ?? -1) 格）")
        }

        // ── In the library ──
        check(part.id == "replay_1790000000.mp4" && odd.id == "replay_1790000000_2.mp4" && !part.isImported, "檔名照規則，同一秒存兩次也不會蓋掉")
        let listed = ClipStore.listClips(in: library)
        check(listed.count == 3 && listed.last?.id == clip.id
              && listed.filter { $0.id != clip.id }.allSatisfy { abs($0.date.timeIntervalSince(recorded) - 1) < 0.01 },
              "排在原片旁邊：同一天、晚一秒")
        let after = try Data(contentsOf: clip.url)
        check(after == before, "原片沒有變動")

        // ── 120 pictures per second ──
        let fast = try await original("replay_120.mp4", seconds: 2, fps: 120)
        let fastPart = try await ClipTrimmer.save(0.5...1.5, of: fast, into: library, now: now)
        pictures = try await numberedPictures(of: fastPart.url)
        check(pictures.map(\.number) == Array(60..<180), "每秒 120 格的影片：一格不少（實際 \(pictures.count) 格）")

        // ── Imported, turned on its side ──
        let turned = try await original("import_1780000000.mov", fileType: .mov, transform: quarterTurnFlag(storedHeight: 240))
        let turnedPart = try await ClipTrimmer.save(1...2, of: turned, into: library, now: now)
        let size = await VideoFacts.read(AVURLAsset(url: turnedPart.url))?.size
        check(turnedPart.isImported && turnedPart.id == "import_1790000000.mp4" && size == CGSize(width: 240, height: 320),
              "匯入的直拍影片：存出來還是直的、還是標示「匯入」（實際 \(size ?? .zero)）")

        // ── What the file says about itself ──
        let frames = syntheticFrames(seconds: 2, fps: 30, keep: { _ in true })
        let exported = try await VideoExporter.export(frames: frames, fps: 30)
        let real = library.appendingPathComponent("replay_real.mp4")
        try fm.moveItem(at: exported, to: real)
        let realPart = try await ClipTrimmer.save(0.5...1.5, of: SavedClip(url: real, date: recorded), into: library, now: now)
        let fields = (await ClipMetadata.read(from: realPart.url)).map(ClipMetadata.fields(of:)) ?? [:]
        check(fields["trim"] == "0.50-1.50" && fields["fps"] == "30" && fields["source"] == "61", "檔案裡記著這是哪一段（\(fields)）")
        let info = await VideoFacts.read(AVURLAsset(url: realPart.url))
        check(info?.size == CGSize(width: 1080, height: 1920), "畫面大小和原片一樣")

        // ── Sound ──
        let noisy = library.appendingPathComponent("import_noisy.mov")
        try await addSound(to: clip.url, savingAs: noisy)
        let noisyPart = try await ClipTrimmer.save(1...2, of: SavedClip(url: noisy, date: recorded), into: library, now: now)
        let sound = try await AVURLAsset(url: noisyPart.url).loadTracks(withMediaType: .audio).first
        let soundLength = try await sound?.load(.timeRange).duration.seconds ?? 0
        check(abs(soundLength - 1) < 0.05, "原片有聲音，存出來也有（\(soundLength) 秒）")

        // ── HDR, what an iPhone camera records by default ──
        let hd = CGSize(width: 1280, height: 720)
        let hdr = library.appendingPathComponent("import_hdr.mov")
        try await makeStillVideo(at: hdr, stored: uprightTestPicture(.standing(centreX: 0.35, top: 0.1, height: 0.8, pictureSize: hd), size: hd),
                                 frames: 10, codecSettings: hdrCodecSettings)
        let hdrPart = try await ClipTrimmer.save(0.2...0.8, of: SavedClip(url: hdr, date: recorded), into: library, now: now)
        let labels = await colourLabels(of: hdrPart.url)
        if let played = Bitmap(await videoFrame(of: hdr, at: 0.4, asPlayed: true)),
           let saved = Bitmap(await videoFrame(of: hdrPart.url, at: 0.2, asPlayed: true)) {
            let spots = [(0.1, 0.5), (0.9, 0.2), (0.7, 0.9), (0.04, 0.02), (0.35, 0.35)]
            check(saved.showsSamePicture(as: played) && saved.isClose(to: played, at: spots, within: 20),
                  "HDR 影片：看起來和播放原片時一樣（標示 \(labels.primaries ?? "無")／\(labels.transfer ?? "無")；"
                  + spots.map { "\(played.rgb($0.0, $0.1))→\(saved.rgb($0.0, $0.1))" }.joined(separator: " ") + "）")
        } else { check(false, "HDR 影片存出來讀得回來") }
    } catch { check(false, "另存一段失敗：\(error)") }

    // ── Failure ──
    let broken = library.appendingPathComponent("replay_broken.mp4")
    try? Data("not a video".utf8).write(to: broken)
    let count = ClipStore.listClips(in: library).count
    do {
        _ = try await ClipTrimmer.save(0...1, of: SavedClip(url: broken, date: recorded), into: library, now: now)
        check(false, "打不開的影片應該回報錯誤")
    } catch {
        let left = (try? fm.contentsOfDirectory(atPath: fm.temporaryDirectory.path))?.filter { $0.hasPrefix("trim_") } ?? []
        check(ClipStore.listClips(in: library).count == count && left.isEmpty, "失敗時說明原因（\(error.localizedDescription)），不留下檔案")
    }
}

/// The video with a second of tone after another under it.
private func addSound(to video: URL, savingAs url: URL) async throws {
    let tone = url.deletingPathExtension().appendingPathExtension("m4a")
    try? FileManager.default.removeItem(at: tone)
    defer { try? FileManager.default.removeItem(at: tone) }
    let seconds = 4.0, rate = 44100.0
    guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(seconds * rate)) else { throw TestVideoError.failed }
    buffer.frameLength = buffer.frameCapacity
    for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData?[0][i] = 0.2 * sin(Float(i) * 0.06) }
    do {
        let file = try AVAudioFile(forWriting: tone, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1])
        try file.write(from: buffer)
    }
    let mix = AVMutableComposition()
    for (source, type) in [(video, AVMediaType.video), (tone, .audio)] {
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: type).first,
              let target = mix.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw TestVideoError.failed }
        try target.insertTimeRange(try await track.load(.timeRange), of: track, at: .zero)
    }
    guard let session = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetPassthrough) else { throw TestVideoError.failed }
    session.outputURL = url
    session.outputFileType = .mov
    await session.export()
    guard session.status == .completed else { throw session.error ?? TestVideoError.failed }
}
