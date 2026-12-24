import Foundation

/// Settings → 問題回饋: what is in the mail. (The pages themselves are not compiled here.)
func testFeedback() async {
    print("\n— 問題回饋 —")
    // ── The words ──
    let mail = Feedback(topic: .analysis, text: "\n 骨架對不上 \n\n", facts: nil)
    check(mail.subject == "ReplayCam 問題回饋：骨架分析", "主旨寫明是哪個部分（\(mail.subject)）")
    check(mail.body == "骨架對不上", "內文前後的空白與空行去掉；不附裝置資料時只有使用者寫的字")
    check(Set(Feedback.Topic.allCases.map(\.name)).count == Feedback.Topic.allCases.count, "每個部分的名稱都不一樣")
    check(!Feedback.isWorthSending("") && !Feedback.isWorthSending(" \n　\n") && Feedback.isWorthSending("壞了"), "沒有寫字（或只有空白）不能寄")
    let withFacts = Feedback(topic: .other, text: "壞了", facts: "App：2.0（1）")
    check(withFacts.body.hasPrefix("壞了\n\n") && withFacts.body.hasSuffix("\nApp：2.0（1）") && withFacts.body.contains("可以刪掉"),
          "裝置資料接在使用者寫的字後面，並說明可以刪掉")

    // ── The link for other mail apps ──
    let tricky = Feedback(topic: .capture, text: "50% & 60fps + 「慢」? #1 a=b;c/d\n第二行 😀", facts: nil)
    let link = tricky.link?.absoluteString ?? ""
    let parts = link.components(separatedBy: "&")
    check(parts.count == 2 && link.hasPrefix("mailto:\(Feedback.address)?subject=") && parts.last?.hasPrefix("body=") == true
          && link.allSatisfy { $0.isASCII && !" +;#\"".contains($0) },
          "開啟別的郵件 App 用的連結：特別的符號都換掉了，不會被切斷或變成空白")
    check(parts.first?.components(separatedBy: "subject=").last?.removingPercentEncoding == tricky.subject
          && parts.last?.dropFirst(5).description.removingPercentEncoding == "50% & 60fps + 「慢」? #1 a=b;c/d\r\n第二行 😀",
          "連結裡的主旨與內文還原回來一字不差，換行照郵件連結的規定")
    check(tricky.plainText.contains(tricky.subject) && tricky.plainText.hasSuffix(tricky.body), "用其他方式傳送時，主旨和內文都在")

    // ── Where it goes ──
    let address = Feedback.address
    if address.isEmpty {
        print("  略過：問題回饋的收件信箱還沒有決定（Feedback.address），郵件會沒有收件人")
    } else {
        check(address.range(of: #"^[A-Za-z0-9._%-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"#, options: .regularExpression) != nil && tricky.plainText.hasPrefix("寄給：\(address)\n"),
              "收件信箱是一個正確的地址")
    }

    // ── How the recordings went ──
    let record = FeedbackFacts.Library.words(for: "ReplayCam v1 fps=30 source=92 output=121 held=29 capture=1080x1920 size=1080x1920 intrinsics=AAAA")
    check(record == "30 fps，相機送來 92 張，影片 121 張（補了 29 張），1080x1920", "錄製紀錄寫成看得懂的話（\(record)）")
    check(FeedbackFacts.Library.words(for: "ReplayCam v1 fps=30 source=92 output=121 held=29 trim=1.00-2.50").hasSuffix("，另存的一段"), "另存的一段有註明")
    check(FeedbackFacts.Library.words(for: "ReplayCam v9 something=else") == "ReplayCam v9 something=else", "看不懂的紀錄照原樣附上")

    // ── The library ──
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent("feedback_\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: folder) }
    let empty = await FeedbackFacts.Library.read(from: folder)
    check(empty.count == 0 && empty.recordings.isEmpty, "片段庫是空的（或還沒有資料夾）也不會出錯")
    // Every third picture is missing in the newest one, as on a phone that cannot keep up.
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    do {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for (number, name) in ["replay_4", "import_9", "replay_3", "replay_2", "replay_1"].enumerated() {
            let frames = syntheticFrames(seconds: 0.5, fps: 30) { number > 0 || $0 % 3 != 1 }
            let clip = folder.appendingPathComponent("\(name).mp4")
            try fm.moveItem(at: try await VideoExporter.export(frames: frames, fps: 30), to: clip)
            try fm.setAttributes([.creationDate: now.addingTimeInterval(Double(-60 * number))], ofItemAtPath: clip.path)
        }
        try Data("not a video".utf8).write(to: folder.appendingPathComponent("replay_5.mp4"))
        try fm.setAttributes([.creationDate: now.addingTimeInterval(-90)], ofItemAtPath: folder.appendingPathComponent("replay_5.mp4").path)
    } catch { check(false, "測試用的片段準備好了（\(error)）"); return }
    let library = await FeedbackFacts.Library.read(from: folder)
    check(library.count == 6 && library.imported == 1 && library.bytes > 10_000, "片段數量、匯入數量、占用空間（\(library.count) 個、匯入 \(library.imported) 個、\(library.bytes) bytes）")
    check(library.recordings.count == 3 && library.recordings[0].contains("補了 5 張") && library.recordings[1].contains("沒有錄製紀錄")
          && library.recordings[2].contains("補了 0 張"),
          "最近 3 支錄製的片段，新的在前；看得出哪一支掉了幀；打不開的也列出來（\(library.recordings.first ?? "-")）")

    let facts = FeedbackFacts(app: "2.0（1）", device: "iPhone17,4", system: "iOS 26.4", capture: "30 fps", library: library).text
    check(facts.components(separatedBy: "\n").count == 9 && !facts.contains("replay_") && !facts.contains("import_"), "裝置資料裡沒有檔名")

    // ── The settings ──
    let saved = UserDefaults(suiteName: "feedback-test")!
    defer { saved.removePersistentDomain(forName: "feedback-test") }
    check(FeedbackFacts.captureSettings(in: saved) == "30 fps、延遲 3 秒、後鏡頭、儲存剛才 10 秒", "沒有改過設定時寫預設值")
    saved.set(120, forKey: "recordingFPS"); saved.set(7.0, forKey: "defaultDelay"); saved.set("front", forKey: "defaultCamera"); saved.set(20.0, forKey: "quickSaveSeconds")
    check(FeedbackFacts.captureSettings(in: saved) == "120 fps、延遲 7 秒、前鏡頭、儲存剛才 20 秒", "改過的設定照改過的寫")
}
