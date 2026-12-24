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
    let small = CGSize(width: 90, height: 160), wide = CGSize(width: 160, height: 100)
    let portrait = CGSize(width: 400, height: 800), landscape = CGSize(width: 800, height: 400)
    // The screen without the notch and the home indicator.
    let upright = CGRect(x: 0, y: 60, width: 400, height: 700), lying = CGRect(x: 60, y: 0, width: 680, height: 380)
    func near(_ a: CGPoint, _ x: CGFloat, _ y: CGFloat) -> Bool { abs(a.x - x) < 0.001 && abs(a.y - y) < 0.001 }
    check(near(M.defaultPreviewPosition(window: small, screen: portrait, area: upright), 347, 258),
          "小視窗預設貼著右邊、在兩顆按鈕下面")
    check(near(M.defaultPreviewPosition(window: wide, screen: landscape, area: lying), 556, 80), "橫向時預設在畫面右上")
    check(near(M.clampPreviewPosition(CGPoint(x: 200, y: 300), window: small, in: upright), 200, 300), "在畫面內的位置不變")
    check(near(M.clampPreviewPosition(CGPoint(x: -50, y: 10), window: small, in: upright), 53, 148)
          && near(M.clampPreviewPosition(CGPoint(x: 999, y: 999), window: small, in: upright), 347, 672),
          "拖出畫面時拉回：整個小視窗都看得到，也不會躲到動態島底下")
    check(near(M.clampPreviewPosition(CGPoint(x: 347, y: 672), window: CGSize(width: 270, height: 480), in: upright), 257, 512),
          "放大後仍然整個看得到")
    check(near(M.clampPreviewPosition(CGPoint(x: 340, y: 480), window: wide, in: lying), 340, 322),
          "轉成橫向後原位置超出畫面，會被拉回")
    check(near(M.clampPreviewPosition(CGPoint(x: 10, y: 10), window: CGSize(width: 480, height: 300), in: upright), 200, 218),
          "放大到比畫面還寬時放在中間")
    check(M.previewBaseSize(imageSize: nil) == CGSize(width: 160, height: 100)
          && M.previewBaseSize(imageSize: CGSize(width: 338, height: 600)) == CGSize(width: 90, height: 160)
          && M.previewBaseSize(imageSize: CGSize(width: 600, height: 338)) == CGSize(width: 160, height: 100),
          "小視窗形狀跟著畫面方向：直式 90×160、橫式或還沒有畫面 160×100")
    check(M.previewScaleRange == 0.8...3.0, "小視窗可縮放 0.8～3 倍")
}

/// Where the round buttons of an upright video screen go. The stages are what the real
/// pages leave for the picture on these devices.
func testStageCorners() {
    print("\n— 影片頁面的按鈕：放在影片旁邊，還是影片的角落 —")
    let upright: CGFloat = 9.0 / 16
    func corners(_ width: CGFloat, _ height: CGFloat, _ aspect: CGFloat) -> StageCorners {
        StageCorners(stage: CGSize(width: width, height: height), aspect: aspect, buttonSize: 44)
    }
    let phone = corners(402, 578, upright), small = corners(375, 433, upright), pad = corners(744, 870, upright)
    check(!phone.areBeside && abs(phone.black - 38.4) < 0.1 && abs(phone.margin - 46.4) < 0.1,
          "一般 iPhone：影片兩旁的黑邊放不下按鈕，放在影片的角落、離影片邊緣 8")
    check(small.areBeside && pad.areBeside, "小手機和 iPad：黑邊夠寬，按鈕放在黑邊上，不蓋到影片")
    let film = corners(402, 578, 16.0 / 9)
    check(!film.areBeside && film.black == 0 && film.margin == 16, "橫的影片：左右沒有黑邊，按鈕離螢幕邊緣 16")
    let straddling = stride(from: CGFloat(200), through: 900, by: 1).filter { height in
        let found = corners(402, height, upright)
        return found.areBeside ? found.black < 44 + 16 : found.margin < found.black + 8
    }
    check(straddling.isEmpty, "不管影片多高，按鈕都不會一半在影片上、一半在黑邊上")
    check(CGSize(width: 1080, height: 1920).aspect == 0.5625 && CGSize.zero.aspect == 0.5625, "還不知道影片尺寸時，當成直的影片")
}
