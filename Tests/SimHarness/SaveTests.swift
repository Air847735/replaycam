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

    // ── 4. The whole flow as the camera uses it: background save, report on the main thread ──
    before = clipNames()
    let outcome: SaveOutcome? = await withTimeout(20) {
        await withCheckedContinuation { (cont: CheckedContinuation<SaveOutcome, Never>) in
            Task { @MainActor in
                ClipSaver.save(frames: frames, fps: 30, intrinsics: nil) { failure in
                    cont.resume(returning: SaveOutcome(failure: failure, onMainThread: Thread.isMainThread))
                }
            }
        }
    }
    check(outcome != nil, "存檔完成後一定會回報（不會卡住）")
    check(outcome?.failure == nil && outcome?.onMainThread == true, "成功時回報沒有錯誤，而且在主執行緒回報")
    let added = clipNames().subtracting(before)
    check(added.count == 1, "片段庫多了一支片段")
    var listed = false
    for _ in 0..<40 where !listed {
        listed = ClipStore.shared.clips.contains { added.contains($0.url.lastPathComponent) }
        if !listed { try? await Task.sleep(for: .milliseconds(50)) }
    }
    check(listed, "片段庫清單已更新，看得到新片段")
    added.forEach { try? fm.removeItem(at: dir.appendingPathComponent($0)) }

    let failed: SaveOutcome? = await withTimeout(20) {
        await withCheckedContinuation { (cont: CheckedContinuation<SaveOutcome, Never>) in
            Task { @MainActor in
                ClipSaver.save(frames: [], fps: 30, intrinsics: nil) { failure in
                    cont.resume(returning: SaveOutcome(failure: failure, onMainThread: Thread.isMainThread))
                }
            }
        }
    }
    check(failed?.failure?.isEmpty == false && failed?.onMainThread == true,
          "失敗時回報原因（\(failed?.failure ?? "無")），同樣在主執行緒")
}

struct SaveOutcome: Sendable {
    let failure: String?
    let onMainThread: Bool
}
