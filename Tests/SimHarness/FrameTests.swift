import AVFoundation
import UIKit

/// The capture pipeline's timing rules, tested without a camera or a clock.
func testFrameTiming() {
    print("\n— 每幀的時間規則：時間戳、中斷判斷、畫面更新間隔 —")
    typealias T = FrameTiming

    // ── Which time a frame is stored under ──
    check(T.captureTime(pts: 100.00, now: 100.02) == 100.00, "相機給的擷取時間合理時就用它，不用收到的時間")
    check(T.captureTime(pts: 99.05, now: 100.0) == 99.05 && T.captureTime(pts: 100.95, now: 100.0) == 100.95,
          "和現在相差不到 1 秒都算合理")
    check(T.captureTime(pts: 99.0, now: 100.0) == 100.0 && T.captureTime(pts: 5.0, now: 100.0) == 100.0
          && T.captureTime(pts: 250.0, now: 100.0) == 100.0, "相差 1 秒以上（別的時鐘）改用收到的時間")
    check(T.captureTime(pts: .nan, now: 100.0) == 100.0 && T.captureTime(pts: .infinity, now: 100.0) == 100.0
          && T.captureTime(pts: -.infinity, now: 100.0) == 100.0, "擷取時間無效（NaN、無限大）改用收到的時間")

    // ── Timestamps handed out to the buffer ──
    var clock = FrameClock()
    check(clock.lastTimestamp == 0, "還沒有畫面時，上一張的時間是 0")
    check(clock.stamp(pts: 500.0, now: 500.01) == .init(time: 500.0, followsGap: false), "第一張不算中斷")
    check(clock.stamp(pts: 500.25, now: 500.26) == .init(time: 500.25, followsGap: false), "正常間隔不算中斷")
    check(clock.stamp(pts: 501.25, now: 501.26) == .init(time: 501.25, followsGap: false), "間隔剛好 1 秒不算中斷")
    check(clock.stamp(pts: 502.5, now: 502.51) == .init(time: 502.5, followsGap: true), "間隔超過 1 秒視為中斷")
    check(clock.stamp(pts: 502.75, now: 502.76) == .init(time: 502.75, followsGap: false), "中斷後的下一張恢復正常")

    let back = clock.stamp(pts: 502.5, now: 502.77)
    check(abs(back.time - 502.7501) < 1e-9 && !back.followsGap, "時間倒退時改成比上一張晚 0.0001 秒")
    let same = clock.stamp(pts: back.time, now: 502.78)
    check(same.time > back.time && abs(same.time - back.time - 0.0001) < 1e-9, "時間相同時也往後推 0.0001 秒")
    var stamps: [TimeInterval] = []
    var jittery = FrameClock()
    for pts in [10.0, 10.03, 10.02, 10.02, 10.07, 9.99, 10.1] {
        stamps.append(jittery.stamp(pts: pts, now: 10.05).time)
    }
    check(zip(stamps, stamps.dropFirst()).allSatisfy { $0 < $1 }, "不管相機時間怎麼跳，發出去的時間戳一定遞增")

    let bogus = clock.stamp(pts: 12.0, now: 503.0)
    check(bogus == .init(time: 503.0, followsGap: false), "擷取時間不可信時用收到的時間，而且不會被誤判成中斷")
    clock.reset()
    check(clock.lastTimestamp == 0 && clock.stamp(pts: 900.0, now: 900.0) == .init(time: 900.0, followsGap: false),
          "重設後重新開始，第一張不算中斷")

    // ── "Every Nth frame" ──
    check(T.displayStride(captureFPS: 30, displayFPS: T.delayedDisplayFPS) == 1
          && T.displayStride(captureFPS: 60, displayFPS: T.delayedDisplayFPS) == 2
          && T.displayStride(captureFPS: 120, displayFPS: T.delayedDisplayFPS) == 4,
          "延遲畫面每秒 30 次：30／60／120fps 時每 1／2／4 張更新一次")
    check(T.displayStride(captureFPS: 30, displayFPS: T.liveDisplayFPS) == 2
          && T.displayStride(captureFPS: 60, displayFPS: T.liveDisplayFPS) == 4
          && T.displayStride(captureFPS: 120, displayFPS: T.liveDisplayFPS) == 8,
          "即時小視窗每秒 15 次：30／60／120fps 時每 2／4／8 張更新一次")
    check(T.displayStride(captureFPS: 24, displayFPS: 30) == 1 && T.displayStride(captureFPS: 0, displayFPS: 30) == 1,
          "相機比畫面慢時每張都更新，間隔不會變成 0")

    // ── "Camera paused" ──
    check(!T.isStalled(lastArrival: 0, startedAt: nil, now: 500), "相機沒有開時不算暫停")
    check(!T.isStalled(lastArrival: 0, startedAt: 497.5, now: 500) && T.isStalled(lastArrival: 0, startedAt: 496.9, now: 500),
          "剛打開相機，先等第一張畫面；3 秒還沒有就算暫停（不會一直停在倒數）")
    check(!T.isStalled(lastArrival: 499.5, startedAt: 400, now: 500) && !T.isStalled(lastArrival: 499.0, startedAt: 400, now: 500),
          "1 秒內有畫面進來不算暫停")
    check(T.isStalled(lastArrival: 498.9, startedAt: 400, now: 500), "超過 1 秒沒有畫面進來算暫停")
}

/// Collects what a `FrameProcessor` sends to the screen.
@MainActor
final class PictureLog {
    var live: [UIImage?] = []
    var delayed: [UIImage?] = []
    var offMain = 0

    func attach(to processor: FrameProcessor) {
        processor.onLivePicture = { [self] picture in
            live.append(picture)
            if !Thread.isMainThread { offMain += 1 }
        }
        processor.onDelayedPicture = { [self] picture in
            delayed.append(picture)
            if !Thread.isMainThread { offMain += 1 }
        }
    }

    func clear() { live = []; delayed = [] }
    var livePictures: [UIImage] { live.compactMap { $0 } }
    var delayedPictures: [UIImage] { delayed.compactMap { $0 } }
}

private func pixelSize(_ image: UIImage) -> CGSize {
    CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
}

/// The per-frame work on its own, without CameraManager: frames go in, the buffer
/// fills and pictures come out.
@MainActor
func testFrameProcessor() async {
    print("\n— 每幀處理（不經過 CameraManager）：緩衝、即時與延遲畫面、中斷、重設 —")
    func settle(_ seconds: Double = 0.4) async { try? await Task.sleep(for: .milliseconds(Int(seconds * 1000))) }
    func frame(at time: TimeInterval = CaptureClock.now) -> CMSampleBuffer {
        makeSampleBuffer(at: time, width: 540, height: 960)
    }

    let processor = FrameProcessor()
    let log = PictureLog()
    log.attach(to: processor)

    check(processor.buffer.count == 0 && processor.lastArrival == 0 && processor.intrinsics == nil
          && processor.captureFPS == 30 && processor.delaySeconds == 3, "一開始：沒有畫面、30fps、延遲 3 秒")

    // ── Buffering and the live picture (30 fps: every 2nd frame) ──
    processor.delaySeconds = 0
    for _ in 0..<30 { autoreleasepool { processor.process(frame()) } }
    await settle()
    let stored = processor.buffer.frames(since: 0).map(\.timestamp)
    check(stored.count == 30, "送進 30 張，緩衝裡就有 30 張（實得 \(stored.count)）")
    check(zip(stored, stored.dropFirst()).allSatisfy { $0 < $1 }, "緩衝裡的時間戳遞增")
    check(log.livePictures.count == 15, "30fps 時即時小視窗每 2 張更新一次：30 張 → 15 次（實得 \(log.livePictures.count)）")
    let liveSize = log.livePictures.first.map(pixelSize)
    check(liveSize.map { max($0.width, $0.height) == 600 && abs($0.width / $0.height - 540.0 / 960.0) < 0.01 } ?? false,
          "即時小視窗的畫面長邊 600 像素、比例不變（實得 \(liveSize.map { "\(Int($0.width))×\(Int($0.height))" } ?? "無")）")
    check(!log.delayedPictures.isEmpty && log.delayed.allSatisfy { $0 != nil },
          "延遲設為 0 時延遲畫面有出來（\(log.delayedPictures.count) 張；解碼來不及的會跳過，不排隊）")
    check(log.delayedPictures.allSatisfy { pixelSize($0) == CGSize(width: 540, height: 960) }, "延遲畫面維持原尺寸，不放大")
    check(log.offMain == 0, "畫面都是在主執行緒送出")
    check(abs(CaptureClock.now - processor.lastArrival) < 1.0, "有記下最後一張畫面的到達時間")

    // ── Reset ──
    log.clear()
    processor.reset()
    await settle(0.2)
    check(processor.buffer.count == 0 && processor.lastArrival == 0, "重設後緩衝清空、到達時間歸零")
    check(log.live.count == 1 && log.live[0] == nil && log.delayed.count == 1 && log.delayed[0] == nil,
          "重設後兩個畫面都被清掉（各送出一次「沒有畫面」）")

    // ── Other frame rates: the stride follows the camera's frame rate ──
    log.clear()
    processor.configure(fps: 60)
    check(processor.captureFPS == 60 && processor.buffer.maxDuration == 30, "60fps：緩衝保留 30 秒")
    for _ in 0..<60 { autoreleasepool { processor.process(frame()) } }
    await settle()
    check(log.livePictures.count == 15, "60fps 時每 4 張更新一次小視窗：60 張 → 15 次（實得 \(log.livePictures.count)）")
    processor.reset()
    await settle(0.2)
    log.clear()
    processor.configure(fps: 120)
    check(processor.captureFPS == 120 && processor.buffer.maxDuration == 20, "120fps：緩衝保留 20 秒")
    for _ in 0..<32 { autoreleasepool { processor.process(frame()) } }
    await settle()
    check(log.livePictures.count == 4, "120fps 時每 8 張更新一次小視窗：32 張 → 4 次（實得 \(log.livePictures.count)）")
    processor.reset()
    processor.configure(fps: 30)
    check(processor.buffer.maxDuration == 35, "30fps：緩衝保留 35 秒")
    await settle(0.2)

    // ── The delay has not been reached yet: no delayed picture ──
    log.clear()
    processor.delaySeconds = 5
    for _ in 0..<10 { autoreleasepool { processor.process(frame()) } }
    await settle()
    check(log.delayed.isEmpty, "緩衝還沒累積到延遲秒數時，不送出延遲畫面")
    check(log.livePictures.count == 5, "這段期間即時小視窗照常更新")

    // ── Camera intrinsics ──
    let matrix = Data((0..<36).map { UInt8($0) })
    let withMatrix = frame()
    CMSetAttachment(withMatrix, key: kCMSampleBufferAttachmentKey_CameraIntrinsicMatrix,
                    value: matrix as CFData, attachmentMode: kCMAttachmentMode_ShouldPropagate)
    processor.process(withMatrix)
    check(processor.intrinsics == matrix, "畫面帶有相機內參時會記下來")
    processor.process(frame())
    check(processor.intrinsics == matrix, "之後的畫面沒帶內參時，保留上一次的")

    // ── Timestamps ──
    processor.reset()
    check(processor.intrinsics == nil, "重設後內參也清掉")
    let early = CaptureClock.now - 0.5
    processor.process(frame(at: early))
    check(abs((processor.buffer.frames(since: 0).last?.timestamp ?? 0) - early) < 1e-6,
          "時間戳用的是相機的擷取時間，不是處理的時間")
    processor.process(frame(at: early - 0.2))
    let pair = processor.buffer.frames(since: 0).map(\.timestamp)
    check(pair.count == 2 && pair[1] > pair[0] && pair[1] - pair[0] < 0.001, "擷取時間倒退的畫面仍然排在後面")
    processor.process(frame(at: CaptureClock.now - 5000))
    let latest = processor.buffer.frames(since: 0).last?.timestamp ?? 0
    check(abs(CaptureClock.now - latest) < 0.5 && processor.buffer.count == 3,
          "擷取時間不可信（差了 5000 秒）時改用收到的時間，緩衝不會被清掉")

    // ── A gap of more than a second: start over ──
    await settle(0.2)
    log.clear()
    await settle(1.2)
    processor.process(frame())
    await settle(0.2)
    check(processor.buffer.count == 1, "停了 1.2 秒後再來的畫面：緩衝重新開始累積（剩 \(processor.buffer.count) 張）")
    check(log.live.first == .some(nil) && log.delayed.first == .some(nil), "中斷後先把兩個舊畫面清掉")

    // ── Freeing memory ──
    for _ in 0..<4 { autoreleasepool { processor.process(frame()) } }
    await settle(0.5)
    for _ in 0..<5 { autoreleasepool { processor.process(frame()) } }
    processor.trim(toLast: 0.25)
    check(processor.buffer.count == 5, "釋放記憶體時只留最近的一段（10 張剩 \(processor.buffer.count) 張）")

    for _ in 0..<3 { processor.noteDroppedFrame(reason: "OutOfBuffers") }
    check(processor.buffer.count == 5, "系統丟幀的通知只做記錄，不影響緩衝")
    processor.reset()
}
