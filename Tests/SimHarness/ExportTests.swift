import AVFoundation
import UIKit

/// A capture timeline `seconds` long at `fps`, keeping only frames for which keep(i) is true
/// (dropped frames simulate a phone that could not keep up).
func syntheticFrames(seconds: Double, fps: Double, base: Double = 5000,
                     keep: (Int) -> Bool) -> [TimestampedFrame] {
    let total = Int(seconds * fps)
    var out: [TimestampedFrame] = []
    for i in 0...total where keep(i) || i == 0 || i == total {
        let t = Double(i) / fps
        out.append(TimestampedFrame(jpegData: makeFrameJPEG(progress: t / seconds), timestamp: base + t))
    }
    return out
}

func runExportCase(name: String, seconds: Double, fps: Int32, keep: (Int) -> Bool) async {
    print("▶︎ 匯出測試：\(name)")
    let frames = syntheticFrames(seconds: seconds, fps: Double(fps), keep: keep)
    let expectedCount = Int(seconds * Double(fps)) + 1
    do {
        let url = try await VideoExporter.export(frames: frames, fps: fps)
        let (samples, duration, nominal) = try await readSamples(url: url)
        print("    來源幀 \(frames.count)／應有 \(expectedCount)，輸出幀 \(samples.count)，長度 \(String(format: "%.3f", duration))s，標稱 \(nominal)fps")
        check(abs(duration - (seconds + 1.0 / Double(fps))) < 2.0 / Double(fps),
              "影片長度 ≈ 實際錄製長度 \(seconds)s（實得 \(String(format: "%.3f", duration))s）")
        // The bar position is the real capture time; it must match where it plays back.
        var worst = 0.0
        for s in samples { if let p = s.barProgress { worst = max(worst, abs(p * seconds - s.pts)) } }
        let maxGap = zip(frames, frames.dropFirst()).map { $1.timestamp - $0.timestamp }.max() ?? 0
        check(worst <= maxGap + 0.02,
              "畫面內容出現的時間正確（最大誤差 \(String(format: "%.3f", worst))s，允許 \(String(format: "%.3f", maxGap + 0.02))s）")
        let deltas = zip(samples, samples.dropFirst()).map { $1.pts - $0.pts }
        let uneven = deltas.filter { abs($0 - 1.0 / Double(fps)) > 0.002 }.count
        check(uneven == 0, "每幀間隔固定 1/\(fps) 秒（不均勻的間隔數：\(uneven)）")

        let info = await ClipMetadata.read(from: url)
        let fields = info.map(ClipMetadata.fields(of:)) ?? [:]
        let expectHeld = expectedCount - frames.count
        check(fields["held"] == "\(expectHeld)" && fields["source"] == "\(frames.count)" && fields["capture"] == "1080x1920",
              "影片內含診斷資訊且補幀數正確（\(info ?? "無")）")
        try? FileManager.default.removeItem(at: url)
    } catch {
        check(false, "匯出失敗：\(error)")
    }
}

func testExport() async {
    await runExportCase(name: "正常 30fps、不掉幀", seconds: 3, fps: 30) { _ in true }
    await runExportCase(name: "30fps、中段掉一半的幀（模擬手機過熱）", seconds: 4, fps: 30) { i in
        !(i > 30 && i < 90 && i % 2 == 0)
    }
    await runExportCase(name: "30fps、整體只收到 1/3 的幀（嚴重掉幀）", seconds: 3, fps: 30) { $0 % 3 == 0 }
    await runExportCase(name: "60fps、隨機掉幀", seconds: 2, fps: 60) { ($0 * 7919) % 5 != 0 }
}

func testClipMetadata() async {
    print("▶︎ 影片內的診斷資訊")
    let jpeg = makeFrameJPEG(progress: 0.2)
    let frames = (0..<15).map { TimestampedFrame(jpegData: jpeg, timestamp: 50 + Double($0) / 30) }
    let intrinsics = Data((0..<36).map { UInt8($0) })
    guard let url = try? await VideoExporter.export(frames: frames, fps: 30, intrinsics: intrinsics) else {
        check(false, "匯出成功"); return
    }
    let fields = (await ClipMetadata.read(from: url)).map(ClipMetadata.fields(of:)) ?? [:]
    check(fields["intrinsics"].flatMap { Data(base64Encoded: $0) } == intrinsics, "相機內參確實寫入檔案並可完整讀回")
    check(fields["fps"] == "30" && fields["output"] == "15" && fields["size"] == "1080x1920", "幀率與輸出尺寸記錄正確")
    try? FileManager.default.removeItem(at: url)
}

func testRotation() async {
    print("▶︎ 錄製中轉動手機（直→橫）")
    var frames: [TimestampedFrame] = []
    let portrait = makeFrameJPEG(progress: 0.5)
    let landscape = makeFrameJPEG(progress: 0.5, size: CGSize(width: 1920, height: 1080))
    for i in 0..<60 {
        frames.append(TimestampedFrame(jpegData: i < 30 ? portrait : landscape, timestamp: 20 + Double(i) / 30))
    }
    guard let url = try? await VideoExporter.export(frames: frames, fps: 30),
          let (samples, _, _) = try? await readSamples(url: url), samples.count == 60 else {
        check(false, "匯出成功且為 60 幀"); return
    }
    check(samples[10].width == 1080 && samples[10].height == 1920, "輸出尺寸依第一幀決定（直式 1080×1920）")
    check(samples[10].topRowBright, "直式畫面填滿整個影格")
    check(!samples[45].topRowBright && samples[45].barProgress != nil, "橫式畫面保持比例置中、上下留黑，不再被拉長變形")
    try? FileManager.default.removeItem(at: url)
}

func testSkeletonExport() async {
    print("▶︎ 骨架影片匯出")
    // Source clip: 2 s; the bar stays in the left third so it never covers the probe point.
    var frames: [TimestampedFrame] = []
    for i in 0..<60 {
        frames.append(TimestampedFrame(jpegData: makeFrameJPEG(progress: Double(i) / 200.0), timestamp: 30 + Double(i) / 30))
    }
    guard let source = try? await VideoExporter.export(frames: frames, fps: 30) else { check(false, "來源影片匯出成功"); return }

    // One pose for the whole clip: joints on a vertical line at x=0.75, y=0.2…0.4
    // (kept away from the middle row, where the test reads the bar position).
    let keypoints = CocoKeypoint.allCases.map { k in
        Keypoint(x: 0.75, y: 0.2 + 0.2 * CGFloat(k.rawValue) / 16.0, confidence: 1.0)
    }
    let pose = PoseResult(boundingBox: CGRect(x: 0.6, y: 0.2, width: 0.3, height: 0.6), confidence: 1, keypoints: keypoints)
    let analyses = (0...20).map { FrameAnalysis(time: Double($0) / 10, poses: [pose], angles: [], imageSize: CGSize(width: 1080, height: 1920)) }
    let probe = CGPoint(x: 0.75, y: 0.2)

    let started = Date()
    do {
        let out = try await SkeletonVideoExporter.export(url: source, analyses: analyses) { _ in }
        let took = Date().timeIntervalSince(started)
        let (src, srcDur, _) = try await readSamples(url: source, probeAt: probe)
        let (dst, dstDur, _) = try await readSamples(url: out, probeAt: probe)
        print("    60 幀耗時 \(String(format: "%.2f", took)) 秒")
        check(dst.count == src.count && abs(dstDur - srcDur) < 0.01, "輸出幀數與長度和原片相同（\(dst.count) 幀／\(String(format: "%.2f", dstDur)) 秒）")
        check(zip(src, dst).allSatisfy { abs($0.pts - $1.pts) < 0.001 }, "每一幀的時間點與原片一致")
        check(zip(src, dst).allSatisfy { abs(($0.barProgress ?? -1) - ($1.barProgress ?? -2)) < 0.01 }, "原始畫面內容保留")
        check(dst.allSatisfy { ($0.probe ?? 0) > 150 }, "骨架確實畫在每一幀上")
        check(src.allSatisfy { ($0.probe ?? 255) < 60 }, "（對照）原片同一位置是黑的")
        // The app's own clips keep the shortcut: a frame without a skeleton is passed on untouched.
        let labels = await colourLabels(of: source)
        check(SkeletonVideoExporter.hasPlainColours(primaries: labels.primaries, transfer: labels.transfer),
              "App 錄的片段是一般色彩，沒有骨架的畫面照原樣使用（標示：\(labels.primaries ?? "無")／\(labels.transfer ?? "無")）")
        try? FileManager.default.removeItem(at: out)

        // Only a stretch. The skeleton starts at 1.0 s of the clip, so it can be told
        // whether every picture gets the skeleton of its own moment.
        let fromOne = analyses.map { FrameAnalysis(time: $0.time, poses: $0.time < 0.95 ? [] : [pose], angles: [], imageSize: $0.imageSize) }
        let part = try await SkeletonVideoExporter.export(url: source, analyses: fromOne, stretch: 0.5...1.5) { _ in }
        let (cut, cutDur, _) = try await readSamples(url: part, probeAt: probe)
        check(cut.count == 30 && abs(cutDur - 1) < 0.01 && abs(cut.first?.pts ?? 9) < 0.001
              && zip(cut, src[15..<45]).allSatisfy { abs(($0.barProgress ?? -1) - ($1.barProgress ?? -2)) < 0.01 },
              "只匯出選的那一段：0.5–1.5 秒剛好 30 格，從 0 秒開始（實際 \(cut.count) 格、\(String(format: "%.2f", cutDur)) 秒）")
        check(cut.enumerated().allSatisfy { ($0.element.probe ?? 0 > 150) == ($0.offset >= 14) },
              "每一格畫的是那個時間的骨架（從第 \(cut.firstIndex { ($0.probe ?? 0) > 150 } ?? -1) 格開始有骨架）")
        try? FileManager.default.removeItem(at: part)
    } catch {
        check(false, "骨架匯出失敗：\(error)")
    }

    // A clip the app recorded, with nobody found in it: every frame is passed on
    // exactly as it is. (A redrawn frame comes out slightly brighter, so redrawing
    // would show here.)
    let ownSize = CGSize(width: 1080, height: 1920)
    let person = DrawnFigure.standing(centreX: 0.5, top: 0.12, height: 0.74, pictureSize: ownSize)
    let personJPEG = UIImage(cgImage: person.image(size: ownSize)).jpegData(compressionQuality: 0.8) ?? Data()
    let ownFrames = (0..<12).map { TimestampedFrame(jpegData: personJPEG, timestamp: 40 + Double($0) / 30) }
    if let own = try? await VideoExporter.export(frames: ownFrames, fps: 30),
       let untouched = try? await SkeletonVideoExporter.export(url: own, analyses: [], progress: { _ in }),
       let before = Bitmap(await videoFrame(of: own, at: 0.2, asPlayed: true)),
       let after = Bitmap(await videoFrame(of: untouched, at: 0.2, asPlayed: true)) {
        // Wall (three places), floor, and the middle of the shirt.
        let places = [(0.1, 0.5), (0.9, 0.5), (0.85, 0.1), (0.5, 0.95), (0.5, 0.38)]
        check(after.width == 1080 && after.height == 1920 && after.isClose(to: before, at: places, within: 3),
              "App 自己錄的片段、沒有辨識到人：每一張都照原樣寫出，顏色完全不變（牆面 \(before.rgb(0.1, 0.5)) → \(after.rgb(0.1, 0.5))）")
        try? FileManager.default.removeItem(at: own); try? FileManager.default.removeItem(at: untouched)
    } else { check(false, "App 自己錄的片段可以匯出骨架影片並讀回") }

    // An unreadable source must fail cleanly, not hang or crash.
    let bogus = FileManager.default.temporaryDirectory.appendingPathComponent("not_a_video.mp4")
    try? Data("hello".utf8).write(to: bogus)
    let outcome: String? = await withTimeout(10) {
        do { _ = try await SkeletonVideoExporter.export(url: bogus, analyses: []) { _ in }; return "completed" }
        catch { return "threw" }
    }
    check(outcome == "threw", "來源檔損壞時回報失敗而不是卡住（結果：\(outcome ?? "卡住")）")
    try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: bogus)
}

func testExportFailure() async {
    print("▶︎ 儲存失敗處理")
    do {
        _ = try await VideoExporter.export(frames: [], fps: 30)
        check(false, "沒有畫面時應回報錯誤")
    } catch {
        check(true, "沒有畫面時回報錯誤而不是當機（\(error.localizedDescription)）")
    }

    // A writer that dies half-way (what happens when the app is backgrounded mid-save).
    let jpeg = makeFrameJPEG(progress: 0.5)
    let frames = (0..<900).map { TimestampedFrame(jpegData: jpeg, timestamp: 100 + Double($0) / 30.0) }
    let size = CGSize(width: 1080, height: 1920)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("fail_test.mp4")
    try? FileManager.default.removeItem(at: url)
    nonisolated(unsafe) let writer = try! AVAssetWriter(outputURL: url, fileType: .mp4)
    nonisolated(unsafe) let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1080, AVVideoHeightKey: 1920])
    nonisolated(unsafe) let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
    writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)

    Task.detached { try? await Task.sleep(for: .milliseconds(300)); writer.cancelWriting() }
    let started = Date()
    let outcome: String? = await withTimeout(10) {
        do {
            try await VideoExporter.writeFrames(frames, slots: Array(frames.indices), fps: 30, exportSize: size,
                                                writer: writer, input: input, adaptor: adaptor)
            return "completed"
        } catch { return "threw" }
    }
    let took = Date().timeIntervalSince(started)
    check(outcome != nil, "寫入器中途停止時不會永久卡住（\(String(format: "%.1f", took)) 秒內結束）")
    check(outcome == "threw", "寫入器中途停止時回報失敗（結果：\(outcome ?? "卡住")）")

    // A failed export must not leave a partial file in the temp folder.
    let tmp = FileManager.default.temporaryDirectory
    let before = Set((try? FileManager.default.contentsOfDirectory(atPath: tmp.path)) ?? [])
    _ = try? await VideoExporter.export(frames: [], fps: 30)
    let after = Set((try? FileManager.default.contentsOfDirectory(atPath: tmp.path)) ?? [])
    check(after.subtracting(before).filter { $0.hasPrefix("replay_") }.isEmpty, "失敗後不留下殘缺檔案")
    try? FileManager.default.removeItem(at: url)
}
