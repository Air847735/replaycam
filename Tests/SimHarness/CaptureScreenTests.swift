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

    // ── Sliders ──
    check(M.delayRange(maxDelay: 30) == 1...30 && M.delayRange(maxDelay: 20) == 1...20, "延遲滑桿：1 秒到緩衝能提供的上限")
    check(M.saveRange(fps: 30) == 3...35 && M.saveRange(fps: 60) == 3...30 && M.saveRange(fps: 120) == 3...20,
          "儲存長度滑桿：3 秒到該幀率的緩衝長度（35／30／20 秒）")
    check(M.delayRange(maxDelay: 0) == 1...1, "上限異常時範圍仍然有效，不會當機")
    check(M.saveLength(requested: 10, bufferDuration: 4.5) == 4.5 && M.saveLength(requested: 10, bufferDuration: 30) == 10,
          "實際儲存長度不超過目前累積的長度")

    // ── Save button ──
    check(M.saveButtonState(bufferFrameCount: 9, isSaving: false) == .preparing
          && M.saveButtonState(bufferFrameCount: 10, isSaving: false) == .ready, "累積滿 10 張才可以儲存")
    check(M.saveButtonState(bufferFrameCount: 500, isSaving: true) == .saving
          && M.saveButtonState(bufferFrameCount: 0, isSaving: true) == .saving, "儲存進行中一律顯示儲存中")
    check(SaveButtonState.preparing.title == "準備中" && SaveButtonState.ready.title == "儲存"
          && SaveButtonState.saving.title == "儲存中", "儲存鍵三種狀態的文字")
    check(SaveButtonState.ready.isEnabled && !SaveButtonState.preparing.isEnabled && !SaveButtonState.saving.isEnabled,
          "只有可儲存時按得下去")

    // ── Live window ──
    let portrait = CGSize(width: 400, height: 800), landscape = CGSize(width: 800, height: 400)
    check(M.defaultPreviewPosition(in: portrait) == CGPoint(x: 340, y: 480), "小視窗預設在右側偏下（寬 85%、高 60%）")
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
