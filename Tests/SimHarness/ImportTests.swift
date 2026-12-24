import AVFoundation
import UIKit

enum TestVideoError: Error { case failed }

/// Writes a small H.264 test video. `draw` paints frame number `index` into a
/// context whose origin is the top-left corner. `transform` becomes the track's
/// rotation flag (what a phone camera writes when it is held upright).
/// `endTime` stretches the last frame so the video lasts that long.
/// `codecSettings` replaces or adds writer settings (for example to write HDR).
func makeTestVideo(at url: URL, size: CGSize, frameTimes: [Double], endTime: Double? = nil,
                   fileType: AVFileType = .mp4, transform: CGAffineTransform = .identity,
                   codecSettings: [String: Any] = [:],
                   draw: (_ index: Int, _ ctx: CGContext, _ size: CGSize) -> Void) async throws {
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: fileType)
    var settings: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.h264,
                                   AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)]
    settings.merge(codecSettings) { _, replacement in replacement }
    guard writer.canApply(outputSettings: settings, forMediaType: .video) else { throw TestVideoError.failed }
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.expectsMediaDataInRealTime = false
    input.transform = transform
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height)])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? TestVideoError.failed }
    writer.startSession(atSourceTime: .zero)
    for (index, time) in frameTimes.enumerated() {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        guard let buffer = pb else { throw TestVideoError.failed }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                               bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
            ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)
            draw(index, ctx, size)
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard adaptor.append(buffer, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)) else {
            throw writer.error ?? TestVideoError.failed
        }
    }
    input.markAsFinished()
    if let endTime { writer.endSession(atSourceTime: CMTime(seconds: endTime, preferredTimescale: 600)) }
    await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? TestVideoError.failed }
}

/// A plain little clip: dark grey with a white bar. `seconds` long (the last frame is held).
private func makePlainVideo(at url: URL, seconds: Double, fileType: AVFileType = .mov) async throws {
    let times = stride(from: 0.0, to: min(seconds, 1.0), by: 0.1).map { $0 }
    try await makeTestVideo(at: url, size: CGSize(width: 320, height: 240), frameTimes: times,
                            endTime: seconds, fileType: fileType) { index, ctx, size in
        ctx.setFillColor(UIColor.darkGray.cgColor); ctx.fill(CGRect(origin: .zero, size: size))
        ctx.setFillColor(UIColor.white.cgColor); ctx.fill(CGRect(x: CGFloat(20 + 20 * index), y: 0, width: 20, height: size.height))
    }
}

/// A file with sound only (no picture), in an MP4 container.
private func makeSoundOnlyFile(at url: URL) -> Bool {
    let m4a = url.deletingPathExtension().appendingPathExtension("m4a")
    try? FileManager.default.removeItem(at: m4a); try? FileManager.default.removeItem(at: url)
    guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1),
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100) else { return false }
    buffer.frameLength = 44100
    do {
        // The file is closed when `file` goes out of scope.
        let file = try AVAudioFile(forWriting: m4a, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1])
        try file.write(from: buffer)
    } catch { return false }
    return (try? FileManager.default.moveItem(at: m4a, to: url)) != nil
}

/// Bringing a video from outside into the library: the rules, without any UI.
@MainActor
func testClipImport() async {
    print("\n— 匯入影片：檢查、命名、複製 —")
    let fm = FileManager.default
    let work = fm.temporaryDirectory.appendingPathComponent("import_test_\(UUID().uuidString)", isDirectory: true)
    let sources = work.appendingPathComponent("sources", isDirectory: true)
    let library = work.appendingPathComponent("library", isDirectory: true)
    try? fm.createDirectory(at: sources, withIntermediateDirectories: true)
    try? fm.createDirectory(at: library, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: work) }
    func names(_ dir: URL) -> Set<String> { Set((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []) }
    /// What importing `source` ends in: the clip, or the error.
    func attempt(_ source: URL, into dir: URL, now: Date = Date()) async -> Result<SavedClip, ClipImporter.ImportError> {
        do { return .success(try await ClipImporter.importVideo(from: source, into: dir, now: now)) }
        catch let error as ClipImporter.ImportError { return .failure(error) }
        catch { return .failure(.copyFailed(reason: "unexpected: \(error)")) }
    }
    func failure(_ result: Result<SavedClip, ClipImporter.ImportError>) -> ClipImporter.ImportError? {
        if case .failure(let error) = result { return error }
        return nil
    }

    // ── Which files the library lists ──
    let listing = work.appendingPathComponent("listing", isDirectory: true)
    try? fm.createDirectory(at: listing, withIntermediateDirectories: true)
    for (i, name) in ["a.mp4", "b.mov", "c.M4V", "d.MOV", "e.txt", "f.jpg", ".hidden.mp4", "g.mp4.part"].enumerated() {
        let url = listing.appendingPathComponent(name)
        try? Data("x".utf8).write(to: url)
        try? fm.setAttributes([.creationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(i) * 100)], ofItemAtPath: url.path)
    }
    let listed = ClipStore.listClips(in: listing)
    check(Set(listed.map(\.id)) == ["a.mp4", "b.mov", "c.M4V", "d.MOV"],
          "片段庫認得 .mp4、.mov、.m4v（大小寫都算），其他檔案不列（實際 \(listed.map(\.id).sorted())）")
    check(listed.map(\.id) == ["d.MOV", "c.M4V", "b.mov", "a.mp4"], "清單由新到舊排列")
    check(ClipStore.listClips(in: work.appendingPathComponent("nowhere")).isEmpty, "資料夾不存在時是空清單，不當機")
    let sizes = work.appendingPathComponent("sizes", isDirectory: true)
    try? fm.createDirectory(at: sizes, withIntermediateDirectories: true)
    for (name, bytes) in [("a.mp4", 1500), ("b.mov", 2500)] { try? Data(count: bytes).write(to: sizes.appendingPathComponent(name)) }
    let used = await ClipStore.bytesUsed(in: sizes), usedNowhere = await ClipStore.bytesUsed(in: work.appendingPathComponent("nowhere"))
    check(used == 4000 && usedNowhere == 0, "設定頁的占用空間是資料夾裡所有檔案加起來（實際 \(used)）")

    // ── A normal import ──
    let movie = sources.appendingPathComponent("Holiday Clip.MOV")
    do { try await makePlainVideo(at: movie, seconds: 1.0) } catch { check(false, "建立測試影片：\(error)"); return }
    // Shot long ago: the import date must not follow this.
    try? fm.setAttributes([.creationDate: Date(timeIntervalSince1970: 1_600_000_000),
                           .modificationDate: Date(timeIntervalSince1970: 1_600_000_000)], ofItemAtPath: movie.path)
    let sourceBytes = try? Data(contentsOf: movie)
    let now = Date()
    let unix = Int(now.timeIntervalSince1970)
    let first = await attempt(movie, into: library, now: now)
    guard case .success(let clip) = first else { check(false, "正常的影片可以匯入（結果：\(first)）"); return }
    check(clip.url.deletingLastPathComponent().standardizedFileURL.path == library.standardizedFileURL.path
          && fm.fileExists(atPath: clip.url.path), "匯入的影片放進片段庫的資料夾")
    check(clip.id == "import_\(unix).mov", "檔名是 import_時間.副檔名，副檔名轉成小寫（\(clip.id)）")
    check((try? Data(contentsOf: clip.url)) == sourceBytes && sourceBytes != nil, "內容和原檔一模一樣（原樣複製，沒有轉檔）")
    check((try? Data(contentsOf: movie)) == sourceBytes, "原檔還在，沒有被更動")
    check(clip.isImported && !SavedClip(url: library.appendingPathComponent("replay_1790000001.mp4"), date: now).isImported,
          "匯入的片段認得出來；自己錄的不算")
    let relisted = ClipStore.listClips(in: library)
    check(relisted.map(\.id) == [clip.id], "片段庫列得出這支匯入的影片")
    check(abs(clip.date.timeIntervalSince(now)) < 0.001 && abs((relisted.first?.date ?? .distantPast).timeIntervalSince(now)) < 1.5,
          "日期算匯入當下，不是原檔的拍攝日期")
    check(ClipGrouping.dateGroups(from: relisted).first?.displayDate == "今天", "所以會出現在「今天」")
    check(names(library) == [clip.id], "片段庫只多出這一個檔案")

    // ── Twice (and three times) within the same second ──
    let second = await attempt(movie, into: library, now: now)
    let third = await attempt(movie, into: library, now: now)
    let secondName = (try? second.get())?.id, thirdName = (try? third.get())?.id
    check(secondName == "import_\(unix)_2.mov" && thirdName == "import_\(unix)_3.mov",
          "同一秒再匯入，檔名加 _2、_3，不會相撞（\(secondName ?? "失敗")、\(thirdName ?? "失敗")）")
    check(names(library).count == 3 && (try? Data(contentsOf: clip.url)) == sourceBytes, "先匯入的那一支沒有被蓋掉")

    // ── Too long ──
    let long = sources.appendingPathComponent("long.mp4")
    let justOver = sources.appendingPathComponent("just_over.mov")
    let justUnder = sources.appendingPathComponent("one_minute.mov")
    do {
        try await makePlainVideo(at: long, seconds: 62, fileType: .mp4)
        try await makePlainVideo(at: justOver, seconds: 60.6)
        try await makePlainVideo(at: justUnder, seconds: 60.3)
    } catch { check(false, "建立長影片：\(error)") }
    var before = names(library)
    let tooLong = failure(await attempt(long, into: library))
    check(tooLong == .tooLong(seconds: 62), "超過 60 秒的影片不匯入（結果：\(String(describing: tooLong))）")
    check(tooLong?.errorDescription == "影片長度 62 秒，超過 60 秒的上限。請先在相簿把影片剪短再匯入。",
          "說明文字寫出實際長度與上限（\(tooLong?.errorDescription ?? "無")）")
    let over = failure(await attempt(justOver, into: library))
    check(over == .tooLong(seconds: 61), "60.6 秒算 61 秒，不匯入")
    check(names(library) == before, "被拒絕的影片沒有在片段庫留下檔案")
    let oneMinute = await attempt(justUnder, into: library)
    check((try? oneMinute.get()) != nil, "相簿裡顯示 1:00 的影片（60.3 秒）可以匯入")
    check(ClipImporter.maxDurationSeconds == 60, "長度上限是一個常數：60 秒")

    // ── Not a video ──
    before = names(library)
    let text = sources.appendingPathComponent("notes.txt")
    let fake = sources.appendingPathComponent("fake.mp4")
    let sound = sources.appendingPathComponent("sound.mp4")
    try? Data("hello".utf8).write(to: text); try? Data("hello".utf8).write(to: fake)
    let textResult = failure(await attempt(text, into: library))
    let fakeResult = failure(await attempt(fake, into: library))
    let missingResult = failure(await attempt(sources.appendingPathComponent("missing.mov"), into: library))
    check(textResult == .unreadable, "不是影片的檔案不匯入")
    check(fakeResult == .unreadable, "副檔名是影片、內容不是的檔案不匯入")
    check(missingResult == .unreadable, "不存在的檔案不匯入")
    if makeSoundOnlyFile(at: sound) {
        let soundResult = failure(await attempt(sound, into: library))
        check(soundResult == .unreadable, "只有聲音、沒有畫面的檔案不匯入")
    } else {
        print("    （略過：這台模擬器做不出只有聲音的測試檔）")
    }
    check(ClipImporter.ImportError.unreadable.errorDescription == "這個影片格式無法讀取", "說明文字：這個影片格式無法讀取")
    check(names(library) == before, "這些都沒有在片段庫留下檔案")

    // ── The library folder cannot be made ──
    let blocker = work.appendingPathComponent("blocker")
    try? Data("file".utf8).write(to: blocker)
    let copyError = failure(await attempt(movie, into: blocker.appendingPathComponent("library")))
    let copyText = copyError?.errorDescription ?? ""
    if case .copyFailed = copyError {
        check(copyText.hasPrefix("無法複製影片（") && copyText.hasSuffix("）") && copyText.count > 9,
              "片段庫的資料夾建不起來時回報原因（\(copyText)）")
    } else { check(false, "片段庫的資料夾建不起來時回報「無法複製影片」（結果：\(String(describing: copyError))）") }

    // ── While the copy is running, and when it is cut short ──
    // The copy is done by a stand-in here, so the test can look at the library
    // half-way through and can make the copy fail after it has written something.
    let staging = ClipImporter.stagingDirectory
    func stagedFiles() -> Set<String> { names(staging) }
    struct CopyCutShort: Error {}
    before = names(library)
    var listedMidCopy: [String]? = nil, namesMidCopy: Set<String>? = nil
    let watched = try? await ClipImporter.importVideo(from: movie, into: library) { from, to in
        try Data("half a video".utf8).write(to: to)          // the copy has started…
        listedMidCopy = ClipStore.listClips(in: library).map(\.id)
        namesMidCopy = names(library)
        try fm.removeItem(at: to)
        try fm.copyItem(at: from, to: to)                     // …and now it is complete
    }
    check(namesMidCopy == before && listedMidCopy?.count == before.count,
          "複製進行到一半時，片段庫裡還沒有這支影片（App 這時被關掉也不會留下壞掉的片段）")
    check(watched != nil && names(library).subtracting(before) == [watched?.id ?? ""]
          && (try? Data(contentsOf: watched?.url ?? movie)) == sourceBytes && stagedFiles().isEmpty,
          "複製完成後才出現在片段庫，內容完整，暫存位置不留檔案")

    before = names(library)
    var cutShort: ClipImporter.ImportError? = nil
    do {
        _ = try await ClipImporter.importVideo(from: movie, into: library) { _, to in
            try Data("half a video".utf8).write(to: to)
            throw CopyCutShort()
        }
    } catch let error as ClipImporter.ImportError { cutShort = error } catch {}
    if case .copyFailed = cutShort {
        check(names(library) == before && stagedFiles().isEmpty, "複製到一半失敗：片段庫和暫存位置都沒有留下檔案")
    } else { check(false, "複製到一半失敗時回報「無法複製影片」（結果：\(String(describing: cutShort))）") }

    // What an import that was cut short by the app being closed leaves behind is
    // cleared away by the next import, and never shows in the library.
    try? fm.createDirectory(at: staging, withIntermediateDirectories: true)
    let leftover = staging.appendingPathComponent("left_behind.mov")
    try? Data("half a video".utf8).write(to: leftover)
    before = names(library)
    let afterLeftover = await attempt(movie, into: library)
    check((try? afterLeftover.get()) != nil && !fm.fileExists(atPath: leftover.path) && stagedFiles().isEmpty
          && names(library).count == before.count + 1,
          "上一次匯入被中斷留下的半個檔案，下次匯入時會清掉，也不會出現在片段庫")

    // The library folder cannot be written to: nothing is left anywhere.
    let locked = work.appendingPathComponent("locked_library", isDirectory: true)
    try? fm.createDirectory(at: locked, withIntermediateDirectories: true)
    try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    let lockedError = failure(await attempt(movie, into: locked))
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
    if case .copyFailed = lockedError {
        check(names(locked).isEmpty && stagedFiles().isEmpty, "片段庫寫不進去時：回報原因，片段庫和暫存位置都沒有留下檔案")
    } else { check(false, "片段庫寫不進去時回報「無法複製影片」（結果：\(String(describing: lockedError))）") }

    // ── The form the pickers use: the outcome as a value ──
    check(ClipImporter.ImportError.photoLibraryFailed.errorDescription == "無法從相簿取得這支影片，請確認網路後再試一次",
          "說明文字：無法從相簿取得這支影片")
    before = names(library)
    let good = await ClipImporter.result(importingFrom: movie, into: library)
    let bad = await ClipImporter.result(importingFrom: long, into: library)
    let goodClip = try? good.get()
    check(goodClip != nil && names(library).subtracting(before) == [goodClip?.id ?? ""] && failure(bad) == .tooLong(seconds: 62),
          "挑選器用的入口：成功時回傳片段，失敗時回傳原因，不留檔案")
    check(names(fm.temporaryDirectory).filter { $0.hasPrefix(ClipImporter.filePrefix) && !$0.hasPrefix("import_test_") }.isEmpty
          && stagedFiles().isEmpty, "暫存資料夾沒有留下匯入的檔案")

    // ── In the real library, treated like a recorded clip ──
    let realDir = ClipStore.clipsDirectory
    let realBefore = names(realDir)
    guard let real = try? await ClipImporter.importVideo(from: movie) else { check(false, "匯入到真正的片段庫"); return }
    ClipStore.shared.refresh()
    var shown = false
    for _ in 0..<40 where !shown {
        shown = ClipStore.shared.clips.contains { $0.id == real.id }
        if !shown { try? await Task.sleep(for: .milliseconds(50)) }
    }
    check(shown && ClipStore.shared.clips.first?.id == real.id, "片段庫清單更新後看得到匯入的影片，排在最前面")
    if let entry = ClipStore.shared.clips.first(where: { $0.id == real.id }) {
        ClipStore.shared.toggleFavorite(entry)
        check(ClipStore.shared.isFavorite(entry), "匯入的影片可以標最愛")
        ClipStore.shared.delete(entry)
        check(!fm.fileExists(atPath: real.url.path) && !ClipStore.shared.isFavorite(entry)
              && !ClipStore.shared.clips.contains { $0.id == real.id }, "也可以刪除，刪除後檔案與最愛都清掉")
    }
    try? fm.removeItem(at: real.url)
    check(names(realDir) == realBefore, "測試結束後片段庫恢復原狀")
}
