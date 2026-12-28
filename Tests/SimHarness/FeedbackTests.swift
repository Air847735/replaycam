import Foundation

/// Settings → 問題回饋: the link that opens the form, and what the app fills in. (The pages
/// themselves are not compiled here, and nothing is sent: there is no request to the form.)
func testFeedback() async {
    print("\n— 問題回饋 —")
    // ── The link to the form ──
    let whole = #"^https://docs\.google\.com/forms/d/e/[A-Za-z0-9_-]{40,}/viewform$"#, number = #"^entry\.[1-9][0-9]+$"#
    check(Feedback.form.range(of: whole, options: .regularExpression) != nil && Feedback.factsQuestion.range(of: number, options: .regularExpression) != nil,
          "表單的連結是給填寫的人用的那一種（不是編輯用的），裝置資料那一題有編號")
    let bare = Feedback.link(facts: nil)?.absoluteString ?? ""
    check(bare.hasPrefix(Feedback.form + "?") && !bare.contains("entry."), "不附裝置資料時，連結裡什麼都沒有帶")
    let tricky = "50% & 60fps + 「慢」? #1 a=b;c/d\n第二行　😀"
    let link = Feedback.link(facts: tricky)?.absoluteString ?? ""
    let parts = link.components(separatedBy: "&\(Feedback.factsQuestion)=")
    check(parts.count == 2 && parts[0] == bare && parts[1].allSatisfy { $0.isASCII && !"&+=?#; /\"".contains($0) },
          "附上的資料填在那一題裡；特別的符號都換掉了，不會被切斷或變成空白")
    check(parts.last?.removingPercentEncoding == tricky, "連結裡的資料還原回來一字不差，換行也在")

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
    let full = Feedback.link(facts: facts)?.absoluteString.count ?? .max
    check(full < 4000, "整份裝置資料放進連結也不會太長（\(full) 個字元）")

    // ── The settings ──
    let saved = UserDefaults(suiteName: "feedback-test")!
    defer { saved.removePersistentDomain(forName: "feedback-test") }
    check(FeedbackFacts.captureSettings(in: saved) == "30 fps、延遲 3 秒、後鏡頭、儲存剛才 10 秒", "沒有改過設定時寫預設值")
    saved.set(120, forKey: "recordingFPS"); saved.set(7.0, forKey: "defaultDelay"); saved.set("front", forKey: "defaultCamera"); saved.set(20.0, forKey: "quickSaveSeconds")
    check(FeedbackFacts.captureSettings(in: saved) == "120 fps、延遲 7 秒、前鏡頭、儲存剛才 20 秒", "改過的設定照改過的寫")
}
