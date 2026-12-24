import CoreGraphics
import Foundation

// The app sends nothing to the network. MediaPipe would like to report usage to
// Google; `OfflineGuard` stops that request before it leaves the machine.

private let reportHost = "play.googleapis.com"      // where MediaPipe 1.5.0 sends its report

/// How a request for Google's report host ends on `session`: the error code, or
/// nil if it got an answer or was still waiting after 5 seconds.
private func refusal(on session: URLSession) async -> Int? {
    let url = URL(string: "https://\(reportHost)/log")!
    let outcome: Int?? = await withTimeout(5) {
        do { _ = try await session.data(from: url); return nil }
        catch { return (error as NSError).code }
    }
    return outcome ?? nil
}

private func stopped() -> Int { OfflineGuard.stoppedRequests[reportHost, default: 0] }

func testOfflineGuard() async {
    print("\n— 不連網：MediaPipe 的使用統計送不出這台機器 —")

    // ── Which hosts are refused (a plain rule) ──
    check(OfflineGuard.refuses(host: reportHost) && OfflineGuard.refuses(host: "googleapis.com")
          && OfflineGuard.refuses(host: "a.b.googleapis.com"), "googleapis.com 和它底下的主機都擋")
    check(OfflineGuard.refuses(host: "PLAY.GoogleAPIs.com") && OfflineGuard.refuses(host: "play.googleapis.com."),
          "大小寫不同、結尾多一個點，都算同一個主機")
    check(!OfflineGuard.refuses(host: "example.com") && !OfflineGuard.refuses(host: "notgoogleapis.com")
          && !OfflineGuard.refuses(host: "googleapis.com.example.org") && !OfflineGuard.refuses(host: nil)
          && !OfflineGuard.refuses(host: ""), "其他主機不擋（名字只是長得像的也不擋）")

    // ── The real library ──
    // MediaPipe sends its report when a model is let go of (or after a minute of
    // use), so the detector is released before the report is looked for. Nothing in
    // the tests asks for the report host themselves until further down, so every
    // request counted here was made by MediaPipe.
    guard let modelPath = ProcessInfo.processInfo.environment["REPLAYCAM_POSE_MODEL"],
          FileManager.default.fileExists(atPath: modelPath) else {
        check(false, "找得到模型檔（run.sh 用 REPLAYCAM_POSE_MODEL 指給測試）"); return
    }
    let size = CGSize(width: 720, height: 1280)
    let picture = DrawnFigure.standing(centreX: 0.5, top: 0.12, height: 0.74, pictureSize: size).image(size: size)
    let before = stopped()
    var poses: [PoseResult] = []
    do {
        let detector = PoseDetector(modelPath: modelPath)
        check(OfflineGuard.isInstalled, "載入骨架模型之前，阻擋就已經裝好")
        poses = detector.detect(in: picture)
    }
    let waitStarted = Date()
    while stopped() == before && Date().timeIntervalSince(waitStarted) < 10 {
        try? await Task.sleep(for: .milliseconds(100))
    }
    check(stopped() > before, "這一次分析結束時，MediaPipe 要送給 Google 的使用統計被攔下來了（這次 \(stopped() - before) 筆；到目前為止攔到的：\(OfflineGuard.stoppedRequests)）")
    check(poses.count == 1, "統計送不出去，不影響分析：照樣辨識出畫面裡的人")

    // ── Every kind of session ──
    let offline = URLError.Code.notConnectedToInternet.rawValue
    let sessions: [(String, URLSession)] = [
        ("暫時性的連線（MediaPipe 用的就是這一種）", URLSession(configuration: .ephemeral)),
        ("一般的連線", URLSession(configuration: .default)),
        ("共用的連線", URLSession.shared),
    ]
    for (name, session) in sessions {
        let before = stopped()
        let started = Date()
        let code = await refusal(on: session)
        let took = Date().timeIntervalSince(started)
        check(code == offline && stopped() == before + 1 && took < 1,
              "\(name)：連到回報主機的請求馬上失敗，沒有送出去（結果 \(code.map(String.init) ?? "有回應或逾時")，\(Int(took * 1000)) 毫秒）")
    }

    // ── It only touches what it should ──
    let configurations = (0..<500).map { $0 % 2 == 0 ? URLSessionConfiguration.ephemeral : URLSessionConfiguration.default }
    check(configurations.allSatisfy { ($0.protocolClasses?.first).map { $0 == RefusedRequest.self } ?? false },
          "每一個新建立的連線設定，第一個問的都是這道阻擋")
    check(configurations.allSatisfy { ($0.protocolClasses?.count ?? 0) > 1 }, "系統原本處理網路請求的部分都還在")
    check(!RefusedRequest.canInit(with: URLRequest(url: URL(string: "https://example.com/")!))
          && !RefusedRequest.canInit(with: URLRequest(url: URL(fileURLWithPath: "/tmp/a.mp4"))),
          "其他主機的請求、讀檔案的請求，這道阻擋都不插手")
}
