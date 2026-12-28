import Foundation

/// The save flow: buffered frames → a clip in the library.
@MainActor
func testClipSaver() async {
    print("▶︎ 存檔流程（畫面 → 片段庫）")
    let fm = FileManager.default
    let dir = ClipStore.clipsDirectory
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    func clipNames() -> Set<String> { Set((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []) }
    func tempClips() -> Set<String> {
        Set(((try? fm.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? []).filter { $0.hasPrefix("replay_") })
    }
    let jpeg = makeFrameJPEG(progress: 0.3)
    let frames = (0..<30).map { TimestampedFrame(jpegData: jpeg, timestamp: 200 + Double($0) / 30) }

    // ── 1. A normal save ──
    var before = clipNames(), tempBefore = tempClips()
    do {
        let url = try await ClipSaver.writeClip(frames: frames, fps: 30, intrinsics: nil)
        check(url.deletingLastPathComponent().standardizedFileURL.path == dir.standardizedFileURL.path,
              "存好的片段放在片段庫的資料夾")
        check(fm.fileExists(atPath: url.path) && url.pathExtension == "mp4" && url.lastPathComponent.hasPrefix("replay_"),
              "檔案確實存在，檔名是 replay_時間.mp4（\(url.lastPathComponent)）")
        check(clipNames().subtracting(before) == [url.lastPathComponent], "片段庫只多出這一支")
        check(tempClips().subtracting(tempBefore).isEmpty, "暫存資料夾沒有留下檔案")
        if let (samples, duration, _) = try? await readSamples(url: url) {
            check(samples.count == 30 && abs(duration - 1.0) < 0.05, "內容完整：30 幀、1 秒（實得 \(samples.count) 幀、\(String(format: "%.2f", duration)) 秒）")
        } else { check(false, "存好的片段可以讀取") }
        try? fm.removeItem(at: url)
    } catch { check(false, "正常存檔不應失敗：\(error)") }

    // ── 2. Nothing to save ──
    before = clipNames(); tempBefore = tempClips()
    do {
        _ = try await ClipSaver.writeClip(frames: [], fps: 30, intrinsics: nil)
        check(false, "沒有畫面時應回報錯誤")
    } catch {
        check(clipNames() == before && tempClips().subtracting(tempBefore).isEmpty, "沒有畫面時回報錯誤，片段庫與暫存資料夾都沒有多出檔案")
    }

    // ── 3. A clip with that name is already there (two saves in the same second) ──
    let now = Int(Date().timeIntervalSince1970)
    let blockers = (now...(now + 6)).map { dir.appendingPathComponent("replay_\($0).mp4") }
    blockers.forEach { try? Data("existing".utf8).write(to: $0) }
    before = clipNames(); tempBefore = tempClips()
    do {
        let url = try await ClipSaver.writeClip(frames: frames, fps: 30, intrinsics: nil)
        check(url.lastPathComponent.hasSuffix("_2.mp4") && clipNames().subtracting(before) == [url.lastPathComponent],
              "同一秒存兩次：第二支改名為 …_2（\(url.lastPathComponent)）")
        check(blockers.allSatisfy { (try? Data(contentsOf: $0)) == Data("existing".utf8) }, "原本的檔案不會被蓋掉")
        check(tempClips().subtracting(tempBefore).isEmpty, "暫存資料夾沒有留下檔案")
        try? fm.removeItem(at: url)
    } catch { check(false, "名字被用掉時應該換一個名字，不應失敗：\(error)") }
    blockers.forEach { try? fm.removeItem(at: $0) }

    // ── The library folder cannot be written to ──
    before = clipNames(); tempBefore = tempClips()
    try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
    do {
        _ = try await ClipSaver.writeClip(frames: frames, fps: 30, intrinsics: nil)
        check(false, "片段庫寫不進去時應回報錯誤")
    } catch {
        check(tempClips().subtracting(tempBefore).isEmpty && clipNames() == before, "搬進片段庫失敗時回報錯誤，暫存檔會清掉")
    }
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)

    // ── 4. Seeing it through (the camera, the player and the skeleton export all use this) ──
    struct Problem: LocalizedError { var errorDescription: String? { "空間不足" } }
    /// Runs a save that fails `failures` times. Tells what happened, one letter each:
    /// w = the work was done, b = waited until the user was back, a = asked whether to try again.
    func run(failures: Int, away: Set<Int> = [], answers: [Bool] = []) async -> (isSaved: Bool, log: String, asked: [String]) {
        var log = "", asked: [String] = [], answers = answers, attempts = 0
        let isSaved = await Saving.run("這一段沒有存成功", waitIfAway: {
            guard away.contains(attempts) else { return false }
            log += "b"
            return true
        }, asksToTryAgain: { problem, reason in
            log += "a"; asked.append("\(problem)：\(reason)")
            return answers.isEmpty ? false : answers.removeFirst()
        }, work: {
            attempts += 1; log += "w"
            if attempts <= failures { throw Problem() }
        })
        return (isSaved, log, asked)
    }
    var run1 = await run(failures: 0)
    check(run1.isSaved && run1.log == "w", "存成功：做一次就好，不問任何問題")
    run1 = await run(failures: 1, away: [1])
    check(run1.isSaved && run1.log == "wbw", "鎖上手機或離開 App 而失敗：等使用者回來，自己再存一次，不打擾他")
    run1 = await run(failures: 1, answers: [true])
    check(run1.isSaved && run1.log == "waw" && run1.asked == ["這一段沒有存成功：空間不足"], "其他失敗：說明原因並問要不要再試，存的是同一段（\(run1.asked)）")
    run1 = await run(failures: 9, away: [1], answers: [true, false])
    check(!run1.isSaved && run1.log == "wbwawa", "一直失敗：每次都問，使用者說「不存了」就停（\(run1.log)）")

    before = clipNames()
    try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
    var reason = ""
    let isSaved = await Saving.run("剛才的片段沒有存成功", asksToTryAgain: { _, why in
        // The reason is gone, and the pictures are still there.
        reason = why
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        return true
    }, work: { _ = try await ClipSaver.writeClip(frames: frames, fps: 30, intrinsics: nil) })
    let added = clipNames().subtracting(before)
    check(isSaved && !reason.isEmpty && added.count == 1, "真的寫不進去時（\(reason)），排除原因後再試一次就存好了")
    added.forEach { try? fm.removeItem(at: dir.appendingPathComponent($0)) }
}

/// Exporting clips: one or several → the photo library. The library itself is not touched.
@MainActor
func testVideosForAlbum() async {
    print("▶︎ 匯出到相簿（一支、好幾支）")
    struct Problem: LocalizedError { var errorDescription: String? { "空間不足。" } }
    let videos = (1...4).map { URL(fileURLWithPath: "/clips/\($0).mp4") }
    var album: [String] = [], tried: [String] = [], asked: [String] = []
    /// Exports `videos`. `refuses` says which ones cannot be saved just now; `answer` is what
    /// the user does when asked whether to try again.
    func export(_ videos: [URL], refuses: @escaping (String) -> Error?, answer: @escaping () -> Bool) async -> (isSaved: Bool, text: String) {
        album = []; tried = []; asked = []
        let forAlbum = VideosForAlbum(videos)
        let isSaved = await Saving.run("影片沒有存到相簿", waitIfAway: { false }, asksToTryAgain: { _, reason in
            asked.append(reason)
            return answer()
        }, work: {
            try await forAlbum.save { url in
                let name = url.deletingPathExtension().lastPathComponent
                tried.append(name)
                if let error = refuses(name) { throw error }
                album.append(name)
            }
        })
        return (isSaved, forAlbum.savedText)
    }

    var result = await export([videos[0]], refuses: { _ in nil }, answer: { false })
    check(result == (true, "已存到相簿") && album == ["1"] && asked.isEmpty, "一支：存好後說「已存到相簿」")

    result = await export(videos, refuses: { _ in nil }, answer: { false })
    check(result == (true, "已把 4 支影片存到相簿") && album == ["1", "2", "3", "4"] && asked.isEmpty, "四支：每一支都存一次，存好後說存了幾支")

    var isFull = true
    result = await export(videos, refuses: { isFull && ["2", "3"].contains($0) ? Problem() : nil }, answer: { isFull = false; return true })
    check(album.sorted() == ["1", "2", "3", "4"] && tried == ["1", "2", "3", "4", "2", "3"], "有兩支沒存到：其他的照樣存，再試一次只補那兩支，不會重複（\(tried.joined(separator: " "))）")
    check(result == (true, "已把 4 支影片存到相簿") && asked == ["4 支裡還有 2 支沒有存到。空間不足。"], "問要不要再試時，說清楚還差幾支（\(asked)）")

    result = await export(videos, refuses: { $0 == "1" ? nil : Problem() }, answer: { false })
    check(!result.isSaved && album == ["1"] && asked.count == 1, "使用者說「不存了」就停，也不會說已經存好")

    result = await export(videos, refuses: { _ in Problem() }, answer: { false })
    check(!result.isSaved && album.isEmpty && asked == ["空間不足。"], "一支都沒存到：只說原因")

    var isAllowed = false
    result = await export(videos, refuses: { _ in isAllowed ? nil : PhotoLibrarySaver.SaveError.noPermission }, answer: { isAllowed = true; return true })
    check(result.isSaved && tried == ["1", "1", "2", "3", "4"] && asked.count == 1 && asked[0].hasPrefix("需要相簿權限"), "沒有相簿權限：不用每一支都試，直接說要去哪裡打開")
}
