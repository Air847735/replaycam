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
        let found = await VideoAnalyzer(modelPath: modelPath).analyze(url: largeClip) { _ in }
        check(!found.isEmpty && found.allSatisfy { $0.imageSize == portrait },
              "比上限大的影片（1440×2560）：分析前先縮到長邊 1920（實際 \(found.first.map { "\(Int($0.imageSize.width))×\(Int($0.imageSize.height))" } ?? "無")）")
        check(found.allSatisfy { $0.poses.count == 1 && largeFigure.worstMiss(of: $0.poses[0]).distance < 0.06 },
              "縮小後關節位置（比例值）不受影響")
    } catch { check(false, "大影片：\(error)") }

    // ── A large sideways video without a flag: only scaled ──
    let wide = CGSize(width: 2560, height: 1440)
    let wideFigure = DrawnFigure.standing(centreX: 0.35, top: 0.1, height: 0.8, pictureSize: wide)
    let wideClip = work.appendingPathComponent("wide.mov")
    do {
        try await makeStillVideo(at: wideClip, stored: uprightTestPicture(wideFigure, size: wide), frames: 4)
        let found = await VideoAnalyzer(modelPath: modelPath).analyze(url: wideClip) { _ in }
        check(!found.isEmpty && found.allSatisfy { $0.imageSize == CGSize(width: 1920, height: 1080) }
              && found.allSatisfy { $0.poses.count == 1 && wideFigure.worstMiss(of: $0.poses[0]).distance < 0.06 },
              "橫式的大影片（2560×1440）：縮到 1920×1080 分析，位置正確")
    } catch { check(false, "橫式大影片：\(error)") }

    // ── A small video is left at its own size ──
    let small = CGSize(width: 640, height: 360)
    let smallFigure = DrawnFigure.standing(centreX: 0.35, top: 0.1, height: 0.8, pictureSize: small)
    let smallClip = work.appendingPathComponent("small.mov")
    do {
        try await makeStillVideo(at: smallClip, stored: uprightTestPicture(smallFigure, size: small), frames: 4)
        let found = await VideoAnalyzer(modelPath: modelPath).analyze(url: smallClip) { _ in }
        check(!found.isEmpty && found.allSatisfy { $0.imageSize == small }, "小影片（640×360）不會被放大")
    } catch { check(false, "小影片：\(error)") }
    check(VideoAnalyzer.maxPictureSide == 1920, "分析畫面的上限是常數：1920")
}
