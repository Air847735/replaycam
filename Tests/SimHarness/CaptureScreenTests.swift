import CoreGraphics
import Foundation

/// The capture screen's rules: what to show while there is no delayed picture,
/// slider limits, the save button, and where the live window may sit.
func testCaptureScreenMath() {
    print("\n— 拍攝畫面：顯示規則、滑桿範圍、儲存鍵、小視窗位置 —")
    typealias M = CaptureScreenMath

    // ── Countdown ──
    check(M.waitSeconds(isRunning: false, delay: 3, bufferDuration: 0) == 0, "相機還沒啟動時不倒數")
    check(M.waitSeconds(isRunning: true, delay: 3, bufferDuration: 0) == 3
          && M.waitSeconds(isRunning: true, delay: 3, bufferDuration: 0.4) == 3
          && M.waitSeconds(isRunning: true, delay: 3, bufferDuration: 2.0) == 1
          && M.waitSeconds(isRunning: true, delay: 3, bufferDuration: 2.5) == 1,
          "倒數＝延遲秒數減掉已累積的秒數，無條件進位")
    check(M.waitSeconds(isRunning: true, delay: 3, bufferDuration: 3) == 0
          && M.waitSeconds(isRunning: true, delay: 3, bufferDuration: 20) == 0, "累積夠了就是 0，不會變負數")

    // ── What is shown while there is no delayed picture ──
    func status(running: Bool = true, stalled: Bool = false, delay: Double = 3, buffered: Double = 0,
                error: String = "", interruption: String? = nil) -> DelayedFeedStatus {
        M.feedStatus(isRunning: running, isStalled: stalled, delay: delay, bufferDuration: buffered,
                     errorMessage: error, interruptionMessage: interruption)
    }
    check(status(running: false) == .starting(error: ""), "相機未啟動：顯示啟動中")
    check(status(running: false, error: "找不到相機") == .starting(error: "找不到相機"), "啟動失敗：帶出錯誤訊息")
    check(status(running: false, stalled: true) == .starting(error: ""), "未啟動優先於暫停")
    check(status(stalled: true, interruption: "相機正被其他 App 使用") == .stalled(message: "相機正被其他 App 使用"),
          "相機暫停且系統有說原因：顯示原因")
    check(status(stalled: true) == .stalled(message: "恢復後會重新開始累積畫面"), "相機暫停但沒有原因：顯示預設說明")
    check(status(stalled: true, buffered: 0) == .stalled(message: M.defaultStallMessage), "暫停優先於倒數")
    check(status(buffered: 1.2) == .countdown(seconds: 2), "緩衝不夠：顯示倒數秒數")
    check(status(buffered: 3.5) == .loading, "緩衝夠了但第一張還沒解出來：顯示讀取中")

    // ── The delay marker on the strip ──
    check(M.delayRange(maxDelay: 30) == 1...30 && M.delayRange(maxDelay: 20) == 1...20, "延遲：1 秒到緩衝能提供的上限")
    check(M.delayRange(maxDelay: 0) == 1...1, "上限異常時範圍仍然有效，不會當機")
    check(M.delay(atStripTime: 30, window: 35, limits: 1...30) == 5 && M.delay(atStripTime: 29.6, window: 35, limits: 1...30) == 5
          && M.delay(atStripTime: 29.4, window: 35, limits: 1...30) == 6, "拉延遲標記：離右邊（現在）幾秒就是延遲幾秒，取整秒")
    check(M.delay(atStripTime: 35, window: 35, limits: 1...30) == 1 && M.delay(atStripTime: 0, window: 35, limits: 1...30) == 30,
          "拉到頭尾時停在 1 秒與最長延遲")

    // ── What the quick save takes (seconds before now) ──
    check(M.quickSaveSpan(length: 10, delay: 5, buffered: 35) == 5...15, "快速儲存：剛剛在畫面上看到的 10 秒（延遲 5 秒 → 15 到 5 秒前）")
    check(M.quickSaveSpan(length: 10, delay: 30, buffered: 35) == 25...35 && M.quickSaveSpan(length: 10, delay: 20, buffered: 20) == 10...20,
          "緩衝沒有那麼久以前的畫面時，往現在的方向移，長度不變")
    check(M.quickSaveSpan(length: 10, delay: 5, buffered: 8) == 0...8 && M.quickSaveSpan(length: 10, delay: 5, buffered: 12) == 2...12,
          "剛開始累積時，有多少存多少")
    check(M.quickSaveSpan(length: 35, delay: 5, buffered: 35) == 0...35 && M.quickSaveSpan(length: 10, delay: 5, buffered: 0) == 0...0,
          "選「全部」就是整個緩衝；沒有畫面時是空的")
    check(M.quickSaveLengths(window: 35) == [5, 10, 15, 20, 30, 35] && M.quickSaveLengths(window: 30) == [5, 10, 15, 20, 30]
          && M.quickSaveLengths(window: 20) == [5, 10, 15, 20], "可以選的長度不超過緩衝，最後一個是全部")

    // ── Save button ──
    check(M.saveButtonState(bufferFrameCount: 9, isSaving: false) == .preparing
          && M.saveButtonState(bufferFrameCount: 10, isSaving: false) == .ready, "累積滿 10 張才可以儲存")
    check(M.saveButtonState(bufferFrameCount: 500, isSaving: true) == .saving
          && M.saveButtonState(bufferFrameCount: 0, isSaving: true) == .saving, "儲存進行中一律顯示儲存中")
    check(M.saveButtonState(bufferFrameCount: 500, isSaving: false, justSaved: true) == .saved
          && M.saveButtonState(bufferFrameCount: 500, isSaving: true, justSaved: true) == .saving
          && M.saveButtonState(bufferFrameCount: 0, isSaving: false, justSaved: true) == .preparing, "剛存好時按鈕會說一聲")
    check(SaveButtonState.preparing.title(action: "儲存這一段") == "準備中" && SaveButtonState.ready.title(action: "儲存這一段") == "儲存這一段"
          && SaveButtonState.saving.title(action: "儲存這一段") == "儲存中" && SaveButtonState.saved.title(action: "儲存這一段") == "已存到片段庫",
          "儲存鍵四種狀態的文字")
    check(SaveButtonState.ready.isEnabled && SaveButtonState.saved.isEnabled
          && !SaveButtonState.preparing.isEnabled && !SaveButtonState.saving.isEnabled, "準備中與儲存中按不下去，剛存好可以再按")

    // ── Live window ──
    let portrait = CGSize(width: 400, height: 800), landscape = CGSize(width: 800, height: 400)
    func near(_ a: CGPoint, _ x: CGFloat, _ y: CGFloat) -> Bool { abs(a.x - x) < 0.001 && abs(a.y - y) < 0.001 }
    check(near(M.defaultPreviewPosition(in: portrait), 340, 224) && near(M.defaultPreviewPosition(in: landscape), 556, 80),
          "小視窗預設在畫面右上，不擋到人的腳")
    check(M.clampPreviewPosition(CGPoint(x: 200, y: 300), in: portrait) == CGPoint(x: 200, y: 300), "在畫面內的位置不變")
    check(M.clampPreviewPosition(CGPoint(x: -50, y: 10), in: portrait) == CGPoint(x: 80, y: 80)
          && M.clampPreviewPosition(CGPoint(x: 999, y: 999), in: portrait) == CGPoint(x: 320, y: 720),
          "拖出畫面時拉回，中心點離邊緣至少 80")
    check(M.clampPreviewPosition(CGPoint(x: 340, y: 480), in: landscape) == CGPoint(x: 340, y: 320),
          "轉成橫向後原位置超出畫面，會被拉回")
    check(M.previewBaseSize(imageSize: nil) == CGSize(width: 160, height: 100)
          && M.previewBaseSize(imageSize: CGSize(width: 338, height: 600)) == CGSize(width: 90, height: 160)
          && M.previewBaseSize(imageSize: CGSize(width: 600, height: 338)) == CGSize(width: 160, height: 100),
          "小視窗形狀跟著畫面方向：直式 90×160、橫式或還沒有畫面 160×100")
    check(M.previewScaleRange == 0.8...3.0, "小視窗可縮放 0.8～3 倍")
}
