import AVFoundation
import UIKit

/// The texts and the orientation table used when starting the camera.
func testCaptureMessages() {
    print("\n— 相機的提示文字與方向對照 —")
    typealias M = CaptureMessages

    check(M.noCamera == "找不到相機" && M.noVideoOutput == "無法建立影片輸出"
          && M.permissionRefused == "需要相機權限才能使用", "相機啟動失敗的三句文字")
    check(CaptureStartProblem.noCamera.message == "找不到相機"
          && CaptureStartProblem.noVideoOutput.message == "無法建立影片輸出", "啟動失敗的原因對應到正確的文字")
    check(M.permissionProblem(for: .denied) == "請到設定中開啟相機權限"
          && M.permissionProblem(for: .restricted) == "相機權限受限", "沒有相機權限時的兩句文字")
    check(M.isFixedInSettings(M.permissionRefused) && M.isFixedInSettings(M.permissionProblem(for: .denied)!)
          && !M.isFixedInSettings(M.permissionProblem(for: .restricted)!) && !M.isFixedInSettings(M.noCamera) && !M.isFixedInSettings(""),
          "只有使用者自己關掉相機權限時，才帶他去「設定」")
    check(M.permissionProblem(for: .authorized) == nil && M.permissionProblem(for: .notDetermined) == nil,
          "已授權或還沒問過時沒有錯誤文字")

    check(M.interruption(for: .videoDeviceNotAvailableInBackground) == "App 在背景時相機會暫停"
          && M.interruption(for: .videoDeviceInUseByAnotherClient) == "相機正被其他 App 使用"
          && M.interruption(for: .videoDeviceNotAvailableWithMultipleForegroundApps) == "分割畫面時無法使用相機"
          && M.interruption(for: .videoDeviceNotAvailableDueToSystemPressure) == "裝置過熱或負載過高，相機已暫停",
          "相機被系統暫停的四種原因各有說明")
    check(M.interruption(for: nil) == "相機暫時無法使用"
          && M.interruption(for: .audioDeviceInUseByAnotherClient) == "相機暫時無法使用", "其他原因或沒有原因時用通用說明")

    check(M.fpsNotice(requested: 120, actual: 60) == "此鏡頭不支援 120fps，已改用 60fps"
          && M.fpsNotice(requested: 60, actual: 30) == "此鏡頭不支援 60fps，已改用 30fps", "幀率被降級時的提示文字")
    check(M.fpsNotice(requested: 30, actual: 30) == nil && M.fpsNotice(requested: 120, actual: 120) == nil
          && M.fpsNotice(requested: 30, actual: 60) == nil, "幀率沒有被降級時不提示")

    typealias C = CaptureSessionController
    check(C.videoOrientation(for: .portrait) == .portrait
          && C.videoOrientation(for: .portraitUpsideDown) == .portraitUpsideDown, "直拿：影像方向和裝置相同")
    check(C.videoOrientation(for: .landscapeLeft) == .landscapeRight
          && C.videoOrientation(for: .landscapeRight) == .landscapeLeft, "橫拿：影像方向和裝置方向左右相反")
    check(C.videoOrientation(for: .faceUp) == .portrait && C.videoOrientation(for: .faceDown) == .portrait
          && C.videoOrientation(for: .unknown) == .portrait, "平放或方向不明時當作直向")
}

/// System notifications → events → what CameraManager does with them, and starting
/// the camera where there is none (the simulator).
@MainActor
func testCaptureEvents() async {
    print("\n— 系統事件監聽與相機啟動 —")
    func settle(_ seconds: Double = 0.05) async { try? await Task.sleep(for: .milliseconds(Int(seconds * 1000))) }
    let center = NotificationCenter.default

    // ── Notifications become events ──
    let monitor = CaptureEventMonitor()
    let session = AVCaptureSession(), otherSession = AVCaptureSession()
    var events: [CaptureEvent] = []
    var offMain = 0
    monitor.start(for: session) { event in
        events.append(event)
        if !Thread.isMainThread { offMain += 1 }
    }

    center.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    await settle()
    check(events == [.memoryWarning], "記憶體警告 → 事件")

    events = []
    center.post(name: AVCaptureSession.wasInterruptedNotification, object: session,
                userInfo: [AVCaptureSessionInterruptionReasonKey: NSNumber(value: 3)])
    center.post(name: AVCaptureSession.wasInterruptedNotification, object: session)
    center.post(name: AVCaptureSession.interruptionEndedNotification, object: session)
    await settle()
    check(events == [.interrupted(reasonCode: 3), .interrupted(reasonCode: nil), .interruptionEnded],
          "相機被暫停（有原因、沒原因）與恢復 → 事件，原因代碼有帶出來")

    events = []
    let failure = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "測試用的錯誤"])
    center.post(name: AVCaptureSession.runtimeErrorNotification, object: session,
                userInfo: [AVCaptureSessionErrorKey: failure])
    center.post(name: AVCaptureSession.runtimeErrorNotification, object: session)
    await settle()
    check(events == [.runtimeError(description: "測試用的錯誤"), .runtimeError(description: "unknown")],
          "相機執行錯誤 → 事件，帶出錯誤說明")

    events = []
    center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
    center.post(name: UIDevice.orientationDidChangeNotification, object: nil)
    await settle()
    check(events == [.thermalStateChanged(ProcessInfo.processInfo.thermalState),
                     .orientationChanged(UIDevice.current.orientation)], "溫度狀態改變、裝置轉向 → 事件")

    events = []
    center.post(name: AVCaptureSession.wasInterruptedNotification, object: otherSession)
    center.post(name: AVCaptureSession.runtimeErrorNotification, object: otherSession)
    await settle()
    check(events.isEmpty, "別的相機 session 的通知不會被當成自己的")

    monitor.start(for: otherSession) { events.append($0) }
    center.post(name: AVCaptureSession.interruptionEndedNotification, object: session)
    center.post(name: AVCaptureSession.interruptionEndedNotification, object: otherSession)
    center.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    await settle()
    check(events == [.interruptionEnded, .memoryWarning], "換了相機後只聽新的那一個，而且不會重複收到")

    events = []
    monitor.stop()
    center.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    center.post(name: AVCaptureSession.wasInterruptedNotification, object: otherSession)
    await settle()
    check(events.isEmpty, "停止監聽後不再收到事件")
    check(offMain == 0, "事件都在主執行緒送出")

    // ── What CameraManager does with them ──
    let camera = CameraManager()
    camera.handle(.interrupted(reasonCode: 3))
    check(camera.interruptionMessage == "相機正被其他 App 使用", "相機被別的 App 佔用：畫面拿得到原因")
    camera.handle(.interrupted(reasonCode: 5))
    check(camera.interruptionMessage == "裝置過熱或負載過高，相機已暫停", "過熱：原因跟著更新")
    camera.handle(.interrupted(reasonCode: nil))
    check(camera.interruptionMessage == "相機暫時無法使用", "系統沒說原因：用通用說明")
    camera.handle(.interruptionEnded)
    check(camera.interruptionMessage == nil, "恢復後原因清掉")

    // Another app had the camera when the page was opened: no frame ever arrived.
    let waiting = CameraManager()
    waiting.startMonitoring()
    await settle(0.7)
    let stalledEarly = waiting.isStalled
    waiting.handle(.interrupted(reasonCode: 3))
    await settle(0.6)
    check(!stalledEarly && waiting.isStalled && waiting.interruptionMessage == "相機正被其他 App 使用",
          "一打開相機就被別的 App 佔用：馬上顯示原因，不會一直停在倒數")
    waiting.handle(.interruptionEnded)
    await settle(0.6)
    check(!waiting.isStalled, "對方用完之後，回到等第一張畫面")
    waiting.stop()

    for _ in 0..<5 { autoreleasepool { camera.process(makeSampleBuffer(at: CaptureClock.now, width: 540, height: 960)) } }
    camera.handle(.memoryWarning)
    camera.handle(.orientationChanged(.landscapeLeft))
    camera.handle(.orientationChanged(.faceUp))
    camera.handle(.thermalStateChanged(.serious))
    camera.handle(.runtimeError(description: "測試"))
    camera.startMonitoring()
    await settle(0.7)
    check(camera.bufferFrameCount == 5 && camera.errorMessage.isEmpty && !camera.isRunning,
          "記憶體警告只丟掉 15 秒以前的畫面；轉向、溫度、執行錯誤在相機沒開時不出錯")

    // ── Starting the camera where there is none ──
    camera.switchCamera()
    check(camera.currentPosition == .front && !camera.isRunning, "切換鏡頭：立刻換成另一顆並回到啟動中")
    // The page undoes 左右翻轉 whenever this changes. It has to, also when the front camera was the first one.
    let selfie = CameraManager()
    selfie.currentPosition = .front
    selfie.switchCamera()
    check(selfie.currentPosition == .back, "預設用前鏡頭時，第一次切換就換成後鏡頭，畫面知道換了")
    selfie.stop()
    for _ in 0..<30 where camera.errorMessage.isEmpty { await settle(0.1) }
    check(camera.errorMessage == "找不到相機", "沒有相機時（模擬器）顯示「找不到相機」，不會當機")
    await settle(0.7)
    check(camera.bufferFrameCount == 0, "切換鏡頭時舊鏡頭累積的畫面全部清掉")
    camera.switchCamera()
    let sensorOn = UIDevice.current.isGeneratingDeviceOrientationNotifications
    camera.stop()
    check(sensorOn && !UIDevice.current.isGeneratingDeviceOrientationNotifications,
          "切換過幾次鏡頭後離開：方向感測有關掉")

    let processor = FrameProcessor()
    let controller = CaptureSessionController(frames: processor)
    for _ in 0..<3 { autoreleasepool { processor.process(makeSampleBuffer(at: CaptureClock.now, width: 540, height: 960)) } }
    var outcome: Result<Int, CaptureStartProblem>?
    var completedOnMain = false
    controller.start(position: .back, requestedFPS: 120, orientation: .portrait) { result in
        outcome = result
        completedOnMain = Thread.isMainThread
    }
    for _ in 0..<30 where outcome == nil { await settle(0.1) }
    var problem: CaptureStartProblem?
    if case .failure(let p)? = outcome { problem = p }
    check(problem == .noCamera && completedOnMain, "相機控制器：找不到相機時在主執行緒回報原因")
    check(processor.buffer.count == 0, "啟動新的相機前，先清掉之前的畫面")
    controller.setOrientation(.landscapeRight)
    controller.restartIfStopped()
    controller.stop()
    await settle(0.2)
    check(processor.lastArrival == 0, "停止相機後回到初始狀態")
}
