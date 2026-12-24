import AVFoundation
import Combine
import UIKit

// Simulates the camera: real BGRA frames, stamped with the host clock, fed into
// CameraManager.process() at a steady rate from a background thread — the same
// entry point the real camera uses. Everything after that (buffering, delay
// lookup, decoding, publishing to the UI, saving) is the app's real code.

let barPeriod = 8.0   // the bar sweeps left→right once every 8 s of clock time

func makeSampleBuffer(at time: TimeInterval, width: Int = 1080, height: Int = 1920) -> CMSampleBuffer {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                        [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
    let buffer = pb!
    CVPixelBufferLockBaseAddress(buffer, [])
    let base = CVPixelBufferGetBaseAddress(buffer)!
    let bpr = CVPixelBufferGetBytesPerRow(buffer)
    memset(base, 0, bpr * height)
    let progress = time.truncatingRemainder(dividingBy: barPeriod) / barPeriod
    let x0 = Int(progress * Double(width - 40))
    for y in 0..<height { memset(base + y * bpr + x0 * 4, 255, 40 * 4) }
    CVPixelBufferUnlockBaseAddress(buffer, [])

    var format: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format)
    var timing = CMSampleTimingInfo(duration: .invalid,
                                    presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 1_000_000_000),
                                    decodeTimeStamp: .invalid)
    var sb: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format!,
                                             sampleTiming: &timing, sampleBufferOut: &sb)
    return sb!
}

/// Clock time (mod barPeriod) encoded in a displayed image, or nil if no bar is visible.
func barTime(in image: UIImage) -> Double? {
    let w = 540, h = 8
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    guard let cg = image.cgImage else { return nil }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    var sum = 0.0, n = 0.0
    for x in 0..<w where pixels[(h / 2) * w * 4 + x * 4] > 128 { sum += Double(x); n += 1 }
    guard n > 0 else { return nil }
    let barW = 40.0 * Double(w) / 1080.0
    return (sum / n - barW / 2) / (Double(w) - barW) * barPeriod
}

/// Feeds frames at a fixed rate on a background thread.
final class FakeCamera: @unchecked Sendable {
    private let lock = NSLock()
    private var _running = false, _paused = false, _fed = 0
    private var _lastFeed: TimeInterval = 0, _maxGap: TimeInterval = 0
    var paused: Bool { get { lock.withLock { _paused } } set { lock.withLock { _paused = newValue; _lastFeed = 0 } } }
    var fed: Int { lock.withLock { _fed } }
    /// Longest pause between two fed frames since the last call (test-machine hiccups).
    func takeMaxGap() -> TimeInterval { lock.withLock { defer { _maxGap = 0 }; return _maxGap } }

    func start(fps: Double, into camera: CameraManager) {
        lock.withLock { _running = true }
        let t = Thread { [self] in
            var next = CaptureClock.now
            while lock.withLock({ _running }) {
                let now = CaptureClock.now
                if now < next { Thread.sleep(forTimeInterval: next - now) }
                next += 1.0 / fps
                if CaptureClock.now - next > 0.5 { next = CaptureClock.now }   // don't burst after a pause
                if paused { continue }
                let stamp = CaptureClock.now
                autoreleasepool { camera.process(makeSampleBuffer(at: stamp)) }
                lock.withLock {
                    _fed += 1
                    if _lastFeed > 0 { _maxGap = max(_maxGap, stamp - _lastFeed) }
                    _lastFeed = stamp
                }
            }
        }
        t.qualityOfService = .userInteractive
        t.start()
    }
    func stop() { lock.withLock { _running = false } }
}

struct DelayedUpdate { let at: TimeInterval; let contentTime: Double?; let isNil: Bool }

/// Difference between two times that wrap every `barPeriod` seconds.
func wrappedDiff(_ a: Double, _ b: Double) -> Double {
    var d = (a - b).truncatingRemainder(dividingBy: barPeriod)
    if d > barPeriod / 2 { d -= barPeriod }
    if d < -barPeriod / 2 { d += barPeriod }
    return d
}

func testDisplayDecode() {
    print("▶︎ 延遲畫面解碼大小")
    let hd = UIImage(data: makeFrameJPEG(progress: 0.5))!
    let shown = hd.decodedForDisplay(maxDimension: 1920)
    let px = shown.map { CGSize(width: $0.size.width * $0.scale, height: $0.size.height * $0.scale) }
    check(px == CGSize(width: 1080, height: 1920), "1080p 畫面維持 1080×1920，不再被放大（實得 \(px.map { "\(Int($0.width))×\(Int($0.height))" } ?? "nil")）")
    let uhd = UIImage(data: makeFrameJPEG(progress: 0.5, size: CGSize(width: 2160, height: 3840)))!
    let small = uhd.decodedForDisplay(maxDimension: 1920)
    let spx = small.map { max($0.size.width * $0.scale, $0.size.height * $0.scale) } ?? 0
    check(spx <= 1921 && spx >= 1900, "超過 1080p 的畫面會縮到長邊 1920（實得 \(Int(spx))）")
    check(shown.flatMap(barTime(in:)) != nil, "解碼後的畫面內容正確可讀")
}

@MainActor
func testPipeline() async {
    print("▶︎ 延遲播放流程（模擬相機 30fps，延遲 2 秒）")
    let camera = CameraManager()
    camera.setDelay(2)
    camera.startMonitoring()

    var updates: [DelayedUpdate] = []
    var liveCount = 0
    var bag = Set<AnyCancellable>()
    camera.delayedPicture.$image.dropFirst().sink { img in
        updates.append(DelayedUpdate(at: CaptureClock.now, contentTime: img.flatMap(barTime(in:)), isNil: img == nil))
    }.store(in: &bag)
    camera.livePicture.$image.dropFirst().sink { if $0 != nil { liveCount += 1 } }.store(in: &bag)

    let fake = FakeCamera()
    let t0 = CaptureClock.now
    fake.start(fps: 30, into: camera)

    func wait(_ s: Double) async { try? await Task.sleep(for: .milliseconds(Int(s * 1000))) }
    func since(_ t: TimeInterval) -> [DelayedUpdate] { updates.filter { $0.at >= t } }
    func fmt(_ v: Double, _ digits: Int = 2) -> String { String(format: "%.\(digits)f", v) }

    // ── Phase 1: normal running ────────────────────────────────────────────
    await wait(5.0)
    let fed = fake.fed
    check(fed > 5 * 30 * 9 / 10, "模擬相機有穩定送出畫面（5 秒送出 \(fed) 幀）")
    let firstShown = updates.first { !$0.isNil }?.at
    check(firstShown != nil && firstShown! - t0 > 1.2, "延遲時間未到之前不顯示畫面（第一張出現在 \(fmt((firstShown ?? t0) - t0)) 秒）")

    let steady = updates.filter { $0.at - t0 > 3.0 && $0.at - t0 < 5.0 && !$0.isNil }
    let errors = steady.compactMap { u in u.contentTime.map { abs(wrappedDiff(u.at - 2.0, $0)) } }
    let worst = errors.max() ?? 99
    check(!errors.isEmpty && worst < 0.12, "畫面內容確實是 2 秒前的（最大誤差 \(fmt(worst, 3)) 秒）")
    let rate = Double(steady.count) / 2.0
    let liveRate = Double(liveCount) / 5.0
    print("    延遲畫面更新率：\(fmt(rate, 1)) 次/秒；即時小視窗：\(fmt(liveRate, 1)) 次/秒")
    check(rate >= 25, "延遲畫面更新率 ≥ 25 次/秒（實得 \(fmt(rate, 1))）")
    check(liveRate >= 13, "即時小視窗更新率 ≥ 13 次/秒（實得 \(fmt(liveRate, 1))）")
    let backwards = zip(steady, steady.dropFirst()).filter { wrappedDiff($1.contentTime ?? 0, $0.contentTime ?? 0) < -0.001 }.count
    check(backwards == 0, "延遲畫面不會倒退跳動（倒退次數 \(backwards)）")
    check(abs(camera.bufferDuration - 5.0) < 0.8 && camera.bufferFrameCount > 120, "緩衝狀態回報正確（\(fmt(camera.bufferDuration, 1)) 秒／\(camera.bufferFrameCount) 幀）")

    // ── Phase 1b: the instant replay, while the camera goes on recording ───
    check(camera.canReplay && camera.replay == nil, "累積幾秒後就可以回放")
    let strip = camera.filmstrip.pictures
    check(strip.count == 2 && abs(strip[1].time - strip[0].time - 35.0 / 12) < 0.1,
          "底片每 \(fmt(35.0 / 12, 1)) 秒多一張小圖（5 秒有 \(strip.count) 張）")
    check(strip.allSatisfy { p in barTime(in: p.image).map { abs(wrappedDiff($0, p.time)) < 0.1 } ?? false },
          "小圖的內容就是那個時間的畫面")
    let openedAt = CaptureClock.now
    camera.startReplay()
    guard let replay = camera.replay else { check(false, "按下回放後開啟回放"); fake.stop(); return }
    check(replay.isPlaying && replay.duration == 35 && abs(replay.limits.upperBound - 35) < 0.001, "按下回放後馬上開始播放")
    check(abs(replay.range.upperBound - 33) < 0.05 && abs(replay.range.lowerBound - replay.limits.lowerBound) < 0.001,
          "選的範圍到延遲畫面剛剛播到的地方為止（\(fmt(replay.range.lowerBound))～\(fmt(replay.range.upperBound))）")
    camera.startReplay()
    check(camera.replay === replay, "已經在回放時再按一次沒有作用")
    let frozen = replay.frames.count
    await wait(1.5)
    check(since(openedAt + 0.3).isEmpty, "回放期間不再解碼延遲畫面")
    check(camera.bufferFrameCount > frozen + 30 && replay.frames.count == frozen,
          "回放期間相機繼續錄（緩衝 \(frozen) → \(camera.bufferFrameCount) 張），回放的內容不變")

    // Choose the last 1.5 s before the replay was opened, and save exactly that.
    replay.beginDrag(.end); replay.drag(.end, to: 35); replay.endDrag(.end)
    replay.beginDrag(.start); replay.drag(.start, to: 33.5); replay.endDrag(.start)
    replay.pause()
    replay.step(by: 1)
    await wait(0.3)
    let newest = replay.frames.last!.timestamp
    let shown = replay.picture.flatMap(barTime(in:))
    check(shown.map { abs(wrappedDiff($0, newest - 35 + replay.position)) < 0.06 } ?? false,
          "回放的畫面就是播放位置那一刻的內容")
    let library = ClipStore.clipsDirectory
    func clipNames() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: library.path)) ?? []) }
    /// Saves, then says how long the new clip is and what is on its first and last picture. Deletes it again.
    func saved(_ save: () -> Void) async -> (duration: Double, first: Double, last: Double)? {
        let before = clipNames()
        save()
        for _ in 0..<100 where camera.isSaving { await wait(0.1) }
        guard let name = clipNames().subtracting(before).first else { return nil }
        let url = library.appendingPathComponent(name)
        defer { try? FileManager.default.removeItem(at: url) }
        guard let (samples, duration, _) = try? await readSamples(url: url),
              let first = samples.first?.barProgress, let last = samples.last?.barProgress else { return nil }
        return (duration, first * barPeriod, last * barPeriod)
    }
    let chosen = await saved { camera.saveReplayRange(); check(camera.isSaving, "按「儲存這一段」後進入儲存中") }
    check(camera.showSuccess && camera.replay === replay, "存好後仍停在回放，可以再選別段")
    if let chosen {
        check(abs(chosen.duration - 1.5) < 0.1, "存下來的長度就是選的 1.5 秒（實得 \(fmt(chosen.duration))）")
        check(abs(wrappedDiff(chosen.first, newest - 1.5)) < 0.08 && abs(wrappedDiff(chosen.last, newest)) < 0.08,
              "存下來的開頭與結尾就是選的那兩個時間點")
    } else { check(false, "片段庫多了選的那一段，而且可以讀取") }

    let closedAt = CaptureClock.now
    camera.endReplay()
    check(camera.replay == nil && camera.delayedPicture.image != nil, "關掉回放後馬上有畫面，不用重新倒數")
    await wait(1.0)
    let resumed = since(closedAt + 0.2).filter { !$0.isNil }
    let resumedError = resumed.compactMap { u in u.contentTime.map { abs(wrappedDiff(u.at - 2.0, $0)) } }.max() ?? 99
    check(resumed.count >= 15 && resumedError < 0.12, "延遲畫面接著播，仍然準確是 2 秒前（最大誤差 \(fmt(resumedError, 3)) 秒）")
    camera.saveReplayRange()
    check(!camera.isSaving, "沒有在回放時，「儲存這一段」沒有作用")

    // ── Phase 2: buffer loses the frames the delay needs (memory warning) ──
    let trimAt = CaptureClock.now
    camera.trimBuffer(toLast: 0.5)
    await wait(0.4)
    check(camera.delayedPicture.image == nil, "緩衝被清掉後不再停留在舊畫面（改顯示倒數）")
    check(!camera.canReplay || camera.bufferDuration >= 1.5, "剩下的畫面太少時不能回放")
    await wait(2.0)
    let back = since(trimAt + 0.4).first { !$0.isNil }
    check(camera.delayedPicture.image != nil && back != nil, "緩衝重新累積後延遲畫面自動恢復")

    // ── Phase 3: camera stops delivering frames (interruption) ─────────────
    await wait(1.0)
    fake.paused = true
    let pausedAt = CaptureClock.now
    await wait(1.8)
    check(camera.delayedPicture.image == nil && camera.livePicture.image == nil, "相機中斷超過 1 秒後不再顯示凍結的舊畫面")
    check(camera.isStalled, "中斷時畫面狀態為「相機暫停中」")
    let stoppedAt = camera.filmstrip.stoppedAt ?? 0
    check(abs(stoppedAt - pausedAt) < 0.1 && camera.bufferDuration < 5, "時間軸停在相機停下來的那一刻，累積的長度不再增加（\(fmt(camera.bufferDuration, 1)) 秒）")
    // Seen last on the delayed picture (2 s behind), however long ago the camera stopped.
    if let last = await saved({ camera.saveJustSeen(seconds: 1.0) }) {
        check(abs(last.duration - 1) < 0.15 && abs(wrappedDiff(last.first, stoppedAt - 3)) < 0.1 && abs(wrappedDiff(last.last, stoppedAt - 2)) < 0.1,
              "相機暫停時按「儲存剛才 1 秒」：存的是停下來之前，延遲畫面上最後看到的那 1 秒（實得 \(fmt(last.duration)) 秒）")
    } else { check(false, "相機暫停時按「儲存剛才」存得下來") }
    camera.startReplay()
    check(camera.replay != nil, "相機暫停時，已經累積的畫面仍然可以回放")
    let countAtResume = camera.bufferFrameCount
    fake.paused = false
    let resumeAt = CaptureClock.now
    await wait(0.1)
    check(camera.bufferFrameCount < 10 && !camera.canReplay, "恢復的當下，存檔與回放馬上變成「準備中」，不會存到已經清掉的畫面")
    await wait(0.7)
    check(camera.bufferFrameCount < 40 && camera.filmstrip.stoppedAt == nil, "中斷後緩衝重新開始累積（恢復前 \(countAtResume) 幀 → 恢復後 0.8 秒 \(camera.bufferFrameCount) 幀）")
    check(camera.replay?.frames.isEmpty == false && camera.filmstrip.pictures.count == 1,
          "正在看的回放不受影響；底片則重新開始")
    camera.endReplay()
    check(camera.delayedPicture.image == nil, "恢復後延遲時間未到之前不顯示中斷前的畫面")
    await wait(2.2)
    let afterResume = since(resumeAt + 2.6).filter { !$0.isNil }
    let resumeErr = afterResume.compactMap { u in u.contentTime.map { abs(wrappedDiff(u.at - 2.0, $0)) } }.max() ?? 99
    check(resumeErr < 0.12, "恢復後延遲畫面仍準確是 2 秒前（最大誤差 \(fmt(resumeErr, 3)) 秒）")
    check(!camera.isStalled, "恢復後「相機暫停中」狀態解除")

    for _ in 0..<3 { camera.noteDroppedFrame(reason: "OutOfBuffers") }   // must be harmless

    // ── Phase 4: save through the real save path ───────────────────────────
    _ = fake.takeMaxGap()
    await wait(2.2)                       // 2 s of footage whose regularity we know
    let feedGap = fake.takeMaxGap()
    let dir = ClipStore.clipsDirectory
    let before = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
    let savedAt = CaptureClock.now
    camera.saveJustSeen(seconds: 1.0)
    check(camera.isSaving, "按下儲存後進入儲存中狀態")
    for _ in 0..<100 where camera.isSaving { await wait(0.1) }
    check(!camera.isSaving, "儲存會結束（不會卡在儲存中）")
    check(camera.showSuccess, "儲存成功旗標正確")
    let after = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
    let new = after.subtracting(before)
    check(new.count == 1, "片段庫多了一個檔案")
    for _ in 0..<40 where !ClipStore.shared.clips.contains(where: { new.contains($0.id) }) { await wait(0.05) }
    check(ClipStore.shared.clips.contains { new.contains($0.id) }, "片段庫清單已更新，看得到新片段")
    if let name = new.first {
        let url = dir.appendingPathComponent(name)
        let info = await ClipMetadata.read(from: url)
        let fields = info.map(ClipMetadata.fields(of:)) ?? [:]
        check(fields["fps"] == "30" && fields["output"] != nil, "儲存的影片帶有診斷資訊（\(info ?? "無")）")
        if feedGap < 0.05 {
            // The fake camera is paced by Thread.sleep, so a frame can land a few ms
            // late and be held once; a real camera's hardware timestamps don't jitter.
            let held = Int(fields["held"] ?? "") ?? 99
            check(held <= 2, "送幀穩定時幾乎沒有補幀（補了 \(held) 幀）")
        } else {
            print("    （測試機送幀不穩，最大間隔 \(fmt(feedGap, 3)) 秒，略過補幀數檢查）")
        }
        if let (samples, duration, _) = try? await readSamples(url: url) {
            check(abs(duration - 1.0) < 0.15, "儲存的影片長度 ≈ 1 秒（實得 \(fmt(duration))）")
            check(samples.count >= 28 && samples.count <= 33, "30fps × 1 秒 ≈ 30 幀（實得 \(samples.count)）")
            // Delay 2 s: what had just been on screen is what was captured 3 to 2 s before.
            let first = samples.first?.barProgress.map { $0 * barPeriod }, last = samples.last?.barProgress.map { $0 * barPeriod }
            check(first.map { abs(wrappedDiff($0, savedAt - 3)) < 0.1 } ?? false && last.map { abs(wrappedDiff($0, savedAt - 2)) < 0.1 } ?? false,
                  "存的就是剛剛在延遲畫面上看到的那 1 秒，不是最近的 1 秒")
        } else { check(false, "儲存的影片可以讀取") }
        try? FileManager.default.removeItem(at: url)
    }

    // ── Phase 5: leaving the camera screen ─────────────────────────────────
    camera.startReplay()
    fake.stop()
    await wait(0.2)
    camera.stop()
    check(camera.replay == nil, "離開拍攝頁時回放一起關掉")
    await wait(0.5)
    check(camera.delayedPicture.image == nil && camera.livePicture.image == nil, "離開拍攝頁後畫面清空")
    check(camera.bufferFrameCount == 0 && !camera.isRunning, "離開拍攝頁後緩衝釋放、狀態為停止")
    check(camera.filmstrip.pictures.isEmpty, "底片也清空")
    camera.startReplay()
    check(camera.replay == nil, "沒有畫面時不會開啟回放")
    camera.saveJustSeen(seconds: 5)
    check(!camera.isSaving, "停止後沒有畫面可存，不會進入儲存中")
    bag.removeAll()
}
