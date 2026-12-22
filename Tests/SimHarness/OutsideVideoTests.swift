import AVFoundation
import UIKit

// Videos that were not recorded by the app: phone-camera clips with a rotation
// flag, and sizes other than 1080×1920.

/// The rotation flag an iPhone camera writes when it is held upright: the stored
/// frames are landscape and are turned a quarter clockwise when played.
func quarterTurnFlag(storedHeight: CGFloat) -> CGAffineTransform {
    CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: storedHeight, ty: 0)
}

/// The picture as it should look when played: the drawn person, and a green
/// square in the top-left corner so a turned or mirrored picture shows.
func uprightTestPicture(_ figure: DrawnFigure, size: CGSize) -> CGImage {
    let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
    return UIGraphicsImageRenderer(size: size, format: fmt).image { rc in
        UIImage(cgImage: figure.image(size: size)).draw(in: CGRect(origin: .zero, size: size))
        UIColor(red: 0, green: 1, blue: 0, alpha: 1).setFill()
        rc.fill(CGRect(x: 0, y: 0, width: size.width * 0.12, height: size.width * 0.12))
    }.cgImage!
}

/// What has to be stored in the file so that, with `flag` applied, the video
/// plays as `upright`.
func storedPicture(for upright: CGImage, flag: CGAffineTransform, storedSize: CGSize) -> CGImage {
    let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
    return UIGraphicsImageRenderer(size: storedSize, format: fmt).image { rc in
        rc.cgContext.concatenate(flag.inverted())
        UIImage(cgImage: upright).draw(in: CGRect(x: 0, y: 0, width: upright.width, height: upright.height))
    }.cgImage!
}

/// A short clip (10 pictures a second) showing `stored` in every frame.
func makeStillVideo(at url: URL, stored: CGImage, flag: CGAffineTransform = .identity, frames: Int = 6) async throws {
    let size = CGSize(width: stored.width, height: stored.height)
    try await makeTestVideo(at: url, size: size, frameTimes: (0..<frames).map { Double($0) / 10 },
                            endTime: Double(frames) / 10, fileType: .mov, transform: flag) { _, ctx, size in
        // The context's origin is top-left; an image drawn into it as it is would come out upside down.
        ctx.saveGState(); ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(stored, in: CGRect(origin: .zero, size: size)); ctx.restoreGState()
    }
}

/// The pixels of a picture, readable by position.
struct Bitmap {
    let width: Int, height: Int
    private let data: [UInt8]
    init?(_ image: CGImage?) {
        guard let image else { return nil }
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
        }
        guard drawn else { return nil }
        width = w; height = h; data = bytes
    }
    /// (r, g, b) at a point given as fractions from the top-left corner.
    func rgb(_ x: Double, _ y: Double) -> (Int, Int, Int) {
        let px = min(width - 1, max(0, Int(x * Double(width)))), py = min(height - 1, max(0, Int(y * Double(height))))
        let i = (py * width + px) * 4
        return (Int(data[i]), Int(data[i + 1]), Int(data[i + 2]))
    }
    func isGreen(_ x: Double, _ y: Double) -> Bool { let c = rgb(x, y); return c.1 > 170 && c.0 < 110 && c.2 < 110 }
    func isWhite(_ x: Double, _ y: Double) -> Bool { let c = rgb(x, y); return c.0 > 200 && c.1 > 200 && c.2 > 200 }
    /// The green corner mark is in the top-left corner and in no other corner.
    var markIsTopLeft: Bool {
        isGreen(0.04, 0.02) && !isGreen(0.96, 0.02) && !isGreen(0.04, 0.98) && !isGreen(0.96, 0.98)
    }
    func isClose(to other: Bitmap, at points: [(Double, Double)], within tolerance: Int = 45) -> Bool {
        points.allSatisfy { p in
            let a = rgb(p.0, p.1), b = other.rgb(p.0, p.1)
            return abs(a.0 - b.0) <= tolerance && abs(a.1 - b.1) <= tolerance && abs(a.2 - b.2) <= tolerance
        }
    }
}

/// One frame of a video. `asPlayed` applies the rotation flag, as a player does;
/// without it this is the picture exactly as it is stored in the file.
func videoFrame(of url: URL, at seconds: Double, asPlayed: Bool) async -> CGImage? {
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    generator.appliesPreferredTrackTransform = asPlayed
    generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
    return try? generator.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600), actualTime: nil)
}

func testOutsideVideos() async {
    print("\n— 外來的影片：帶旋轉標記、不同解析度 —")
    guard let modelPath = ProcessInfo.processInfo.environment["REPLAYCAM_POSE_MODEL"] else {
        check(false, "測試找得到模型檔"); return
    }
    let fm = FileManager.default
    let work = fm.temporaryDirectory.appendingPathComponent("outside_test_\(UUID().uuidString)", isDirectory: true)
    try? fm.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: work) }
    func size(_ image: CGImage?) -> String { image.map { "\($0.width)×\($0.height)" } ?? "讀不到" }
    /// Points away from the person, the skeleton and the corner mark.
    let backgroundPoints: [(Double, Double)] = [(0.1, 0.5), (0.9, 0.5), (0.5, 0.95), (0.85, 0.1)]

    // ── A phone-camera clip: stored sideways (1920×1080) with a quarter-turn flag ──
    let portrait = CGSize(width: 1080, height: 1920)
    let figure = DrawnFigure.standing(centreX: 0.5, top: 0.12, height: 0.74, pictureSize: portrait)
    let upright = uprightTestPicture(figure, size: portrait)
    let flag = quarterTurnFlag(storedHeight: 1080)
    let phoneClip = work.appendingPathComponent("phone.mov")
    do {
        try await makeStillVideo(at: phoneClip, stored: storedPicture(for: upright, flag: flag,
                                                                      storedSize: CGSize(width: 1920, height: 1080)), flag: flag)
    } catch { check(false, "建立帶旋轉標記的測試影片：\(error)"); return }

    let played = await videoFrame(of: phoneClip, at: 0.3, asPlayed: true)
    let stored = await videoFrame(of: phoneClip, at: 0.3, asPlayed: false)
    guard let playedPixels = Bitmap(played) else { check(false, "測試影片讀得回來"); return }
    check(size(stored) == "1920×1080" && size(played) == "1080×1920" && playedPixels.markIsTopLeft,
          "（對照）測試影片：檔案裡存的是橫的 1920×1080，播放時轉正成 1080×1920，綠色記號在左上角")

    let analyses = await VideoAnalyzer(modelPath: modelPath).analyze(url: phoneClip) { _ in }
    check(analyses.count == 6 && analyses.allSatisfy { $0.imageSize == portrait },
          "分析用的是轉正後的畫面（\(analyses.first.map { "\(Int($0.imageSize.width))×\(Int($0.imageSize.height))" } ?? "無")）")
    check(analyses.allSatisfy { $0.poses.count == 1 && figure.worstMiss(of: $0.poses[0]).distance < 0.06 },
          "轉正後辨識出的關節位置正確")

    /// Where the left-shoulder dot is drawn: the position the analysis found.
    func foundShoulder(_ analyses: [FrameAnalysis]) -> (x: Double, y: Double) {
        let joint = analyses.nearest(to: 0.3)?.poses.first?.keypoints[CocoKeypoint.leftShoulder.rawValue]
        return (Double(joint?.x ?? 0), Double(joint?.y ?? 0))
    }
    let shoulder = foundShoulder(analyses)
    do {
        let out = try await SkeletonVideoExporter.export(url: phoneClip, analyses: analyses) { _ in }
        let frame = await videoFrame(of: out, at: 0.3, asPlayed: true)
        let raw = await videoFrame(of: out, at: 0.3, asPlayed: false)
        check(size(frame) == "1080×1920" && size(raw) == "1080×1920",
              "骨架影片的尺寸是轉正後的 1080×1920（實際 \(size(frame))）")
        if let pixels = Bitmap(frame) {
            check(pixels.markIsTopLeft, "骨架影片的畫面是正的：綠色記號在左上角")
            check(pixels.isClose(to: playedPixels, at: backgroundPoints), "畫面內容和播放原片時看到的一樣，沒有被壓扁或轉向")
            check(pixels.isWhite(shoulder.x, shoulder.y) && !playedPixels.isWhite(shoulder.x, shoulder.y),
                  "骨架畫在人身上：肩膀的位置有關節白點")
        } else { check(false, "骨架影片讀得回來") }
        let (samples, duration, _) = try await readSamples(url: out)
        check(samples.count == 6 && abs(duration - 0.6) < 0.02, "幀數與長度和原片相同（\(samples.count) 幀／\(String(format: "%.2f", duration)) 秒）")
        try? fm.removeItem(at: out)
    } catch { check(false, "帶旋轉標記的影片可以匯出骨架影片：\(error)") }

    // Frames in which nobody was found must be turned upright as well.
    let nobody = analyses.map { FrameAnalysis(time: $0.time, poses: [], angles: [], imageSize: $0.imageSize) }
    do {
        let out = try await SkeletonVideoExporter.export(url: phoneClip, analyses: nobody) { _ in }
        let frame = await videoFrame(of: out, at: 0.3, asPlayed: true)
        if let pixels = Bitmap(frame) {
            check(size(frame) == "1080×1920" && pixels.markIsTopLeft && pixels.isClose(to: playedPixels, at: backgroundPoints)
                  && !pixels.isWhite(shoulder.x, shoulder.y),
                  "沒有辨識到人的畫面一樣會轉正（尺寸 \(size(frame))），只是不畫骨架")
        } else { check(false, "沒有辨識到人時，骨架影片讀得回來") }
        try? fm.removeItem(at: out)
    } catch { check(false, "沒有辨識到人時也能匯出：\(error)") }

    // ── The same, larger than the limit: stored 2560×1440 with the flag → shown 1440×2560 ──
    let largePortrait = CGSize(width: 1440, height: 2560)
    let largeFigure = DrawnFigure.standing(centreX: 0.5, top: 0.12, height: 0.74, pictureSize: largePortrait)
    let largeFlag = quarterTurnFlag(storedHeight: 1440)
    let largeClip = work.appendingPathComponent("large_phone.mov")
    do {
        try await makeStillVideo(at: largeClip,
                                 stored: storedPicture(for: uprightTestPicture(largeFigure, size: largePortrait), flag: largeFlag,
                                                       storedSize: CGSize(width: 2560, height: 1440)),
                                 flag: largeFlag, frames: 4)
        let largePlayed = Bitmap(await videoFrame(of: largeClip, at: 0.2, asPlayed: true))
        let found = await VideoAnalyzer(modelPath: modelPath).analyze(url: largeClip) { _ in }
        check(!found.isEmpty && found.allSatisfy { $0.imageSize == portrait },
              "比上限大的影片（1440×2560）：分析前先縮到長邊 1920（實際 \(found.first.map { "\(Int($0.imageSize.width))×\(Int($0.imageSize.height))" } ?? "無")）")
        check(found.allSatisfy { $0.poses.count == 1 && largeFigure.worstMiss(of: $0.poses[0]).distance < 0.06 },
              "縮小後關節位置（比例值）不受影響")
        let out = try await SkeletonVideoExporter.export(url: largeClip, analyses: found) { _ in }
        let frame = await videoFrame(of: out, at: 0.2, asPlayed: true)
        let dot = foundShoulder(found)
        if let pixels = Bitmap(frame), let largePlayed {
            check(size(frame) == "1080×1920", "骨架影片縮到長邊 1920：1080×1920（實際 \(size(frame))）")
            check(pixels.markIsTopLeft && pixels.isClose(to: largePlayed, at: backgroundPoints) && pixels.isWhite(dot.x, dot.y),
                  "縮小後畫面是正的、內容相同，骨架畫在人身上")
        } else { check(false, "大影片的骨架影片讀得回來") }
        try? fm.removeItem(at: out)
    } catch { check(false, "大影片：\(error)") }

    // ── A large sideways video without a flag: only scaled ──
    let wide = CGSize(width: 2560, height: 1440)
    let wideFigure = DrawnFigure.standing(centreX: 0.35, top: 0.1, height: 0.8, pictureSize: wide)
    let wideClip = work.appendingPathComponent("wide.mov")
    do {
        try await makeStillVideo(at: wideClip, stored: uprightTestPicture(wideFigure, size: wide), frames: 4)
        let widePlayed = Bitmap(await videoFrame(of: wideClip, at: 0.2, asPlayed: true))
        let found = await VideoAnalyzer(modelPath: modelPath).analyze(url: wideClip) { _ in }
        check(!found.isEmpty && found.allSatisfy { $0.imageSize == CGSize(width: 1920, height: 1080) }
              && found.allSatisfy { $0.poses.count == 1 && wideFigure.worstMiss(of: $0.poses[0]).distance < 0.06 },
              "橫式的大影片（2560×1440）：縮到 1920×1080 分析，位置正確")
        let out = try await SkeletonVideoExporter.export(url: wideClip, analyses: found) { _ in }
        let frame = await videoFrame(of: out, at: 0.2, asPlayed: true)
        let dot = foundShoulder(found)
        if let pixels = Bitmap(frame), let widePlayed {
            check(size(frame) == "1920×1080" && pixels.markIsTopLeft && pixels.isClose(to: widePlayed, at: backgroundPoints)
                  && pixels.isWhite(dot.x, dot.y), "骨架影片是 1920×1080，畫面與骨架位置正確（實際 \(size(frame))）")
        } else { check(false, "橫式大影片的骨架影片讀得回來") }
        try? fm.removeItem(at: out)
    } catch { check(false, "橫式大影片：\(error)") }

    // ── A small video is left at its own size ──
    let small = CGSize(width: 640, height: 360)
    let smallFigure = DrawnFigure.standing(centreX: 0.35, top: 0.1, height: 0.8, pictureSize: small)
    let smallClip = work.appendingPathComponent("small.mov")
    do {
        try await makeStillVideo(at: smallClip, stored: uprightTestPicture(smallFigure, size: small), frames: 4)
        let found = await VideoAnalyzer(modelPath: modelPath).analyze(url: smallClip) { _ in }
        check(!found.isEmpty && found.allSatisfy { $0.imageSize == small }, "小影片（640×360）不會被放大")
        let out = try await SkeletonVideoExporter.export(url: smallClip, analyses: found) { _ in }
        let frame = await videoFrame(of: out, at: 0.2, asPlayed: true)
        check(size(frame) == "640×360" && Bitmap(frame)?.markIsTopLeft == true, "骨架影片維持 640×360（實際 \(size(frame))）")
        try? fm.removeItem(at: out)
    } catch { check(false, "小影片：\(error)") }

    // ── The rule itself ──
    func layout(_ w: CGFloat, _ h: CGFloat, _ flag: CGAffineTransform = .identity) -> SkeletonFrameLayout {
        SkeletonFrameLayout(naturalSize: CGSize(width: w, height: h), preferredTransform: flag)
    }
    func output(_ l: SkeletonFrameLayout) -> String { "\(Int(l.outputSize.width))×\(Int(l.outputSize.height))" }
    let own = layout(1080, 1920), ownWide = layout(1920, 1080)
    check(output(own) == "1080×1920" && own.frameTransform.isIdentity && output(ownWide) == "1920×1080" && ownWide.frameTransform.isIdentity,
          "App 自己錄的片段：尺寸不變，畫面照原樣使用，不重畫")
    let turned = layout(1920, 1080, quarterTurnFlag(storedHeight: 1080))
    // The stored frame's top-left corner ends up as the shown picture's top-right corner.
    // (Positions here are measured from the bottom-left, as the frame is handled when drawing.)
    let corner = CGPoint(x: 0, y: 1080).applying(turned.frameTransform)
    check(output(turned) == "1080×1920" && !turned.frameTransform.isIdentity
          && abs(corner.x - 1080) < 0.001 && abs(corner.y - 1920) < 0.001, "帶四分之一圈旋轉標記的影片：輸出轉正後的尺寸")
    let upsideDown = layout(1920, 1080, CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1920, ty: 1080))
    let flipped = CGPoint(x: 0, y: 1080).applying(upsideDown.frameTransform)
    check(output(upsideDown) == "1920×1080" && abs(flipped.x - 1920) < 0.001 && abs(flipped.y) < 0.001,
          "上下顛倒拍的影片（旋轉半圈）：尺寸不變，畫面轉回正的")
    check(output(layout(3840, 2160)) == "1920×1080" && output(layout(2160, 3840)) == "1080×1920"
          && output(layout(3840, 2160, quarterTurnFlag(storedHeight: 2160))) == "1080×1920"
          && output(layout(4032, 3024)) == "1920×1440", "4K 等大影片：等比例縮到長邊 1920")
    check(output(layout(853, 480)) == "852×480" && output(layout(640, 360)) == "640×360",
          "寬高取偶數（影片編碼的要求）；小影片不放大")
    check(SkeletonFrameLayout.maxOutputSide == 1920 && VideoAnalyzer.maxPictureSide == 1920, "兩個上限都是常數：1920")
}
