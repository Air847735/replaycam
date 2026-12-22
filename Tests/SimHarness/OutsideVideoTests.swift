import AVFoundation
import UIKit
import VideoToolbox

// Videos that were not recorded by the app: phone-camera clips with a rotation
// flag, sizes other than 1080×1920, HDR colours, and camcorder formats whose
// stored frames are not what is shown (non-square pixels, an unused border).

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
func makeStillVideo(at url: URL, stored: CGImage, flag: CGAffineTransform = .identity, frames: Int = 6,
                    codecSettings: [String: Any] = [:]) async throws {
    let size = CGSize(width: stored.width, height: stored.height)
    try await makeTestVideo(at: url, size: size, frameTimes: (0..<frames).map { Double($0) / 10 },
                            endTime: Double(frames) / 10, fileType: .mov, transform: flag,
                            codecSettings: codecSettings) { _, ctx, size in
        // The context's origin is top-left; an image drawn into it as it is would come out upside down.
        ctx.saveGState(); ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(stored, in: CGRect(origin: .zero, size: size)); ctx.restoreGState()
    }
}

/// Writer settings for a clip like the HDR video an iPhone camera records by
/// default: HEVC, 10 bits a channel, BT.2020 colours with the HLG curve.
let hdrCodecSettings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.hevc,
    AVVideoCompressionPropertiesKey: [AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel as String],
    AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020]]

/// The colour labels written in a video: its primaries and its transfer curve.
func colourLabels(of url: URL) async -> (primaries: String?, transfer: String?) {
    guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
          let format = try? await track.load(.formatDescriptions).first else { return (nil, nil) }
    func label(_ key: CFString) -> String? { CMFormatDescriptionGetExtension(format, extensionKey: key) as? String }
    return (label(kCMFormatDescriptionExtension_ColorPrimaries), label(kCMFormatDescriptionExtension_TransferFunction))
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
    func isRed(_ x: Double, _ y: Double) -> Bool { let c = rgb(x, y); return c.0 > 170 && c.1 < 110 && c.2 < 110 }
    /// The blue of the drawn person's shirt (and not the lighter blue of a bone).
    func isShirt(_ x: Double, _ y: Double) -> Bool {
        let c = rgb(x, y); return c.2 > 120 && c.2 > c.0 + 60 && c.2 > c.1 + 40 && c.1 < 150
    }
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
    /// How much of the picture differs from `other`: the share of a 60×60 grid of
    /// points at which the colours are not close. The two may differ in size.
    func shareDiffering(from other: Bitmap) -> Double {
        let side = 60
        var differing = 0
        for row in 0..<side {
            for column in 0..<side where !isClose(to: other, at: [((Double(column) + 0.5) / Double(side),
                                                                   (Double(row) + 0.5) / Double(side))]) {
                differing += 1
            }
        }
        return Double(differing) / Double(side * side)
    }
    /// The same picture as `other`, give or take a skeleton drawn on it (a skeleton
    /// covers well under 1% of the picture). A picture that is shifted, squeezed or
    /// turned, or that shows a border it should not, differs at many more points.
    func showsSamePicture(as other: Bitmap) -> Bool { shareDiffering(from: other) < 0.03 }
    func percentDiffering(from other: Bitmap) -> String { String(format: "%.1f%%", shareDiffering(from: other) * 100) }
}

/// One frame of a video. `asPlayed` applies the rotation flag, as a player does;
/// without it this is the picture exactly as it is stored in the file.
func videoFrame(of url: URL, at seconds: Double, asPlayed: Bool) async -> CGImage? {
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    generator.appliesPreferredTrackTransform = asPlayed
    generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
    return try? generator.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600), actualTime: nil)
}

/// The size of the frames as they are stored in the file — before the pixel
/// shape, the unused border and the rotation flag are taken into account.
func storedFrameSize(of url: URL) async -> CGSize? {
    guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
          let format = try? await track.load(.formatDescriptions).first else { return nil }
    let stored = CMVideoFormatDescriptionGetDimensions(format)
    return CGSize(width: Int(stored.width), height: Int(stored.height))
}

/// `picture` drawn to fill `size` exactly, squeezed if the shapes differ.
func fitted(_ picture: CGImage, into size: CGSize) -> CGImage {
    let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
    return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
        UIImage(cgImage: picture).draw(in: CGRect(origin: .zero, size: size))
    }.cgImage!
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
    func dimensions(_ size: CGSize?) -> String { size.map { "\(Int($0.width))×\(Int($0.height))" } ?? "讀不到" }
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
    /// The middle of the body the analysis found: half-way between the shoulders
    /// and the hips. No bone crosses it, so the skeleton video shows the person's
    /// shirt there — but only if the picture under the skeleton is where the
    /// skeleton is. (A joint dot alone says nothing about the picture: it is drawn
    /// at the found position whatever is underneath.)
    func foundTorso(_ analyses: [FrameAnalysis]) -> (x: Double, y: Double) {
        guard let joints = analyses.nearest(to: 0.3)?.poses.first?.keypoints else { return (0, 0) }
        let corners = [CocoKeypoint.leftShoulder, .rightShoulder, .leftHip, .rightHip].map { joints[$0.rawValue] }
        return (corners.map { Double($0.x) }.reduce(0, +) / 4, corners.map { Double($0.y) }.reduce(0, +) / 4)
    }
    let shoulder = foundShoulder(analyses), torso = foundTorso(analyses)
    do {
        let out = try await SkeletonVideoExporter.export(url: phoneClip, analyses: analyses) { _ in }
        let frame = await videoFrame(of: out, at: 0.3, asPlayed: true)
        let raw = await videoFrame(of: out, at: 0.3, asPlayed: false)
        check(size(frame) == "1080×1920" && size(raw) == "1080×1920",
              "骨架影片的尺寸是轉正後的 1080×1920（實際 \(size(frame))）")
        if let pixels = Bitmap(frame) {
            check(pixels.markIsTopLeft, "骨架影片的畫面是正的：綠色記號在左上角")
            check(pixels.showsSamePicture(as: playedPixels),
                  "畫面內容和播放原片時看到的一樣，沒有被壓扁、移位或轉向（整張比對，只有 \(pixels.percentDiffering(from: playedPixels)) 不同：畫上去的骨架）")
            check(pixels.isWhite(shoulder.x, shoulder.y) && !playedPixels.isWhite(shoulder.x, shoulder.y)
                  && pixels.isShirt(torso.x, torso.y),
                  "骨架畫在人身上：肩膀的位置有關節白點，骨架中間露出的是這個人的上衣")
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
            check(size(frame) == "1080×1920" && pixels.markIsTopLeft && pixels.showsSamePicture(as: playedPixels)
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
        let dot = foundShoulder(found), body = foundTorso(found)
        if let pixels = Bitmap(frame), let largePlayed {
            check(size(frame) == "1080×1920", "骨架影片縮到長邊 1920：1080×1920（實際 \(size(frame))）")
            check(pixels.markIsTopLeft && pixels.showsSamePicture(as: largePlayed) && pixels.isWhite(dot.x, dot.y)
                  && pixels.isShirt(body.x, body.y), "縮小後畫面是正的、內容相同，骨架畫在人身上")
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
        let dot = foundShoulder(found), body = foundTorso(found)
        if let pixels = Bitmap(frame), let widePlayed {
            check(size(frame) == "1920×1080" && pixels.markIsTopLeft && pixels.showsSamePicture(as: widePlayed)
                  && pixels.isWhite(dot.x, dot.y) && pixels.isShirt(body.x, body.y),
                  "骨架影片是 1920×1080，畫面與骨架位置正確（實際 \(size(frame))）")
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

    // ── The other rotation flags a phone writes: half a turn, and a quarter turn the other way ──
    let landscape = CGSize(width: 1920, height: 1080)
    let otherFlags: [(name: String, shown: CGSize, centreX: Double, flag: CGAffineTransform)] = [
        ("橫拍、手機轉了半圈（旋轉 180°）", landscape, 0.35, CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1920, ty: 1080)),
        ("直拍、手機上下顛倒（旋轉 270°）", portrait, 0.5, CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1920)),
    ]
    for (index, item) in otherFlags.enumerated() {
        let turnedFigure = DrawnFigure.standing(centreX: item.centreX, top: 0.12, height: 0.74, pictureSize: item.shown)
        let clip = work.appendingPathComponent("turned_\(index).mov")
        let shownSize = "\(Int(item.shown.width))×\(Int(item.shown.height))"
        do {
            try await makeStillVideo(at: clip, stored: storedPicture(for: uprightTestPicture(turnedFigure, size: item.shown),
                                                                     flag: item.flag, storedSize: landscape),
                                     flag: item.flag, frames: 4)
            let asStored = await videoFrame(of: clip, at: 0.2, asPlayed: false)
            let asPlayed = await videoFrame(of: clip, at: 0.2, asPlayed: true)
            guard let playedPixels = Bitmap(asPlayed) else { check(false, "\(item.name)：測試影片讀得回來"); continue }
            check(size(asStored) == "1920×1080" && Bitmap(asStored)?.markIsTopLeft == false
                  && size(asPlayed) == shownSize && playedPixels.markIsTopLeft,
                  "（對照）\(item.name)：檔案裡存的畫面是轉過的，播放時才轉正成 \(shownSize)")
            let found = await VideoAnalyzer(modelPath: modelPath).analyze(url: clip) { _ in }
            check(!found.isEmpty && found.allSatisfy { $0.imageSize == item.shown && $0.poses.count == 1
                                                       && turnedFigure.worstMiss(of: $0.poses[0]).distance < 0.06 },
                  "\(item.name)：分析用轉正後的畫面，關節位置正確")
            let out = try await SkeletonVideoExporter.export(url: clip, analyses: found) { _ in }
            let frame = await videoFrame(of: out, at: 0.2, asPlayed: true)
            let dot = foundShoulder(found), body = foundTorso(found)
            if let pixels = Bitmap(frame) {
                check(size(frame) == shownSize && pixels.markIsTopLeft && pixels.showsSamePicture(as: playedPixels)
                      && pixels.isWhite(dot.x, dot.y) && pixels.isShirt(body.x, body.y),
                      "\(item.name)：骨架影片是正的 \(shownSize)，骨架畫在人身上（實際 \(size(frame))）")
            } else { check(false, "\(item.name)：骨架影片讀得回來") }
            try? fm.removeItem(at: out)
        } catch { check(false, "\(item.name)：\(error)") }
    }

    // ── Stored frames that are not what is shown: non-square pixels, an unused border ──
    // Camcorder and broadcast formats. A player stretches the stored frame to the
    // shape it is shown in and leaves the border out; the skeleton video must too.
    func pixelShape(_ horizontal: Int, _ vertical: Int) -> [String: Any] {
        [AVVideoPixelAspectRatioKey: [AVVideoPixelAspectRatioHorizontalSpacingKey: horizontal,
                                      AVVideoPixelAspectRatioVerticalSpacingKey: vertical]]
    }
    let dvShown = CGSize(width: 854, height: 480)
    let dvFigure = DrawnFigure.standing(centreX: 0.35, top: 0.1, height: 0.8, pictureSize: dvShown)
    let hdvFigure = DrawnFigure.standing(centreX: 0.35, top: 0.1, height: 0.8, pictureSize: landscape)
    // The shown part is off-centre: a border left in, or cut from the wrong side, shows.
    let shownPart = CGRect(x: 60, y: 10, width: 1200, height: 680)       // inside 1280×720, from the top-left
    let borderFigure = DrawnFigure.standing(centreX: 0.35, top: 0.1, height: 0.8, pictureSize: shownPart.size)
    let bordered: CGImage = {
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 1280, height: 720), format: fmt).image { rc in
            UIColor.red.setFill(); rc.fill(CGRect(x: 0, y: 0, width: 1280, height: 720))
            UIImage(cgImage: uprightTestPicture(borderFigure, size: shownPart.size)).draw(in: shownPart)
        }.cgImage!
    }()
    var borderSettings = pixelShape(1, 1)
    borderSettings[AVVideoCleanApertureKey] = [
        AVVideoCleanApertureWidthKey: Int(shownPart.width), AVVideoCleanApertureHeightKey: Int(shownPart.height),
        AVVideoCleanApertureHorizontalOffsetKey: Int(shownPart.midX) - 640, AVVideoCleanApertureVerticalOffsetKey: Int(shownPart.midY) - 360]
    let oddClips: [(name: String, stored: CGImage, flag: CGAffineTransform, compression: [String: Any], figure: DrawnFigure,
                    storedSize: String, played: String, output: String)] = [
        ("舊式攝影機的寬螢幕影片（像素是寬的）", fitted(uprightTestPicture(dvFigure, size: dvShown), into: CGSize(width: 720, height: 480)),
         .identity, pixelShape(32, 27), dvFigure, "720×480", "853×480", "852×480"),
        ("HDV 攝影機的影片（像素是寬的）", fitted(uprightTestPicture(hdvFigure, size: landscape), into: CGSize(width: 1440, height: 1080)),
         .identity, pixelShape(4, 3), hdvFigure, "1440×1080", "1920×1080", "1920×1080"),
        ("外圍有一圈不顯示的邊的影片", bordered, .identity, borderSettings, borderFigure, "1280×720", "1200×680", "1200×680"),
        ("像素是寬的、又帶旋轉標記的影片", fitted(storedPicture(for: upright, flag: flag, storedSize: landscape),
                                                 into: CGSize(width: 1440, height: 1080)),
         flag, pixelShape(4, 3), figure, "1440×1080", "1080×1920", "1080×1920"),
    ]
    for (index, item) in oddClips.enumerated() {
        let clip = work.appendingPathComponent("odd_\(index).mov")
        do {
            try await makeStillVideo(at: clip, stored: item.stored, flag: item.flag, frames: 4,
                                     codecSettings: [AVVideoCompressionPropertiesKey: item.compression])
            let asPlayed = await videoFrame(of: clip, at: 0.2, asPlayed: true)
            guard let playedPixels = Bitmap(asPlayed) else { check(false, "\(item.name)：測試影片讀得回來"); continue }
            let edges: [(Double, Double)] = [(0.004, 0.5), (0.996, 0.5), (0.5, 0.006), (0.5, 0.994)]
            let storedSize = dimensions(await storedFrameSize(of: clip))
            check(storedSize == item.storedSize && size(asPlayed) == item.played
                  && playedPixels.markIsTopLeft && !edges.contains { playedPixels.isRed($0.0, $0.1) },
                  "（對照）\(item.name)：檔案裡存的是 \(item.storedSize)，播放時看到的是 \(item.played)")
            let found = await VideoAnalyzer(modelPath: modelPath).analyze(url: clip) { _ in }
            check(!found.isEmpty && found.allSatisfy { dimensions($0.imageSize) == item.played && $0.poses.count == 1
                                                       && item.figure.worstMiss(of: $0.poses[0]).distance < 0.06 },
                  "\(item.name)：分析用的是播放時看到的畫面，關節位置正確")
            let dot = foundShoulder(found), body = foundTorso(found)
            let out = try await SkeletonVideoExporter.export(url: clip, analyses: found) { _ in }
            let frame = await videoFrame(of: out, at: 0.2, asPlayed: true)
            if let pixels = Bitmap(frame) {
                check(size(frame) == item.output && pixels.markIsTopLeft && pixels.showsSamePicture(as: playedPixels)
                      && pixels.isWhite(dot.x, dot.y) && pixels.isShirt(body.x, body.y),
                      "\(item.name)：骨架影片是 \(item.output)，畫面和播放時看到的一樣，骨架畫在人身上（實際 \(size(frame))，畫面有 \(pixels.percentDiffering(from: playedPixels)) 不同）")
            } else { check(false, "\(item.name)：骨架影片讀得回來") }
            try? fm.removeItem(at: out)
            let nobodyFound = found.map { FrameAnalysis(time: $0.time, poses: [], angles: [], imageSize: $0.imageSize) }
            let bare = try await SkeletonVideoExporter.export(url: clip, analyses: nobodyFound) { _ in }
            let bareFrame = await videoFrame(of: bare, at: 0.2, asPlayed: true)
            if let pixels = Bitmap(bareFrame) {
                check(size(bareFrame) == item.output && pixels.markIsTopLeft && pixels.showsSamePicture(as: playedPixels)
                      && !pixels.isWhite(dot.x, dot.y),
                      "\(item.name)：沒有辨識到人的畫面也和播放時看到的一樣（畫面有 \(pixels.percentDiffering(from: playedPixels)) 不同）")
            } else { check(false, "\(item.name)：沒有辨識到人時，骨架影片讀得回來") }
            try? fm.removeItem(at: bare)
        } catch { check(false, "\(item.name)：\(error)") }
    }

    // ── An HDR clip: what an iPhone camera records by default ──
    // Redrawn frames come out in plain colours. If frames without a skeleton were
    // copied untouched, they would keep their HDR values and the video would
    // flicker between the two looks.
    let hd = CGSize(width: 1280, height: 720)
    let hdrFigure = DrawnFigure.standing(centreX: 0.35, top: 0.1, height: 0.8, pictureSize: hd)
    let hdrClip = work.appendingPathComponent("hdr.mov")
    do {
        try await makeStillVideo(at: hdrClip, stored: uprightTestPicture(hdrFigure, size: hd), frames: 10,
                                 codecSettings: hdrCodecSettings)
        let labels = await colourLabels(of: hdrClip)
        check(labels.transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String)
              && !SkeletonVideoExporter.hasPlainColours(primaries: labels.primaries, transfer: labels.transfer),
              "（對照）測試影片是 HDR（標示：\(labels.primaries ?? "無")／\(labels.transfer ?? "無")）")
        let hdrPlayed = Bitmap(await videoFrame(of: hdrClip, at: 0.2, asPlayed: true))
        let found = await VideoAnalyzer(modelPath: modelPath).analyze(url: hdrClip) { _ in }
        check(found.count == 10 && found.allSatisfy { $0.poses.count == 1 && hdrFigure.worstMiss(of: $0.poses[0]).distance < 0.06 },
              "HDR 影片：辨識得到人，關節位置正確")
        // The person is "lost" in the second half of the clip: no skeleton on those frames.
        let lostLater = found.map { $0.time < 0.5 ? $0 : FrameAnalysis(time: $0.time, poses: [], angles: [], imageSize: $0.imageSize) }
        let out = try await SkeletonVideoExporter.export(url: hdrClip, analyses: lostLater) { _ in }
        let dot = foundShoulder(found)
        if let drawn = Bitmap(await videoFrame(of: out, at: 0.2, asPlayed: true)),
           let plain = Bitmap(await videoFrame(of: out, at: 0.8, asPlayed: true)), let hdrPlayed {
            check(drawn.isWhite(dot.x, dot.y) && !plain.isWhite(dot.x, dot.y), "（對照）前半有骨架，後半沒有")
            check(drawn.isClose(to: plain, at: backgroundPoints, within: 12),
                  "HDR 影片：有骨架和沒骨架的畫面顏色一致，不會忽亮忽暗（左側背景 \(drawn.rgb(0.1, 0.5)) 與 \(plain.rgb(0.1, 0.5))）")
            check(drawn.isClose(to: hdrPlayed, at: backgroundPoints, within: 20) && plain.isClose(to: hdrPlayed, at: backgroundPoints, within: 20),
                  "顏色和播放原片時看到的接近（原片 \(hdrPlayed.rgb(0.1, 0.5))）")
        } else { check(false, "HDR 影片的骨架影片讀得回來") }
        let outLabels = await colourLabels(of: out)
        check(SkeletonVideoExporter.hasPlainColours(primaries: outLabels.primaries, transfer: outLabels.transfer),
              "骨架影片本身是一般色彩（標示：\(outLabels.primaries ?? "無")／\(outLabels.transfer ?? "無")）")
        try? fm.removeItem(at: out)
    } catch { check(false, "HDR 影片：\(error)") }

    // A clip in plain colours keeps the shortcut: frames without a skeleton are
    // passed on exactly as they are.
    do {
        let plainLabels = await colourLabels(of: smallClip)
        let nobodyThere = [FrameAnalysis(time: 0, poses: [], angles: [], imageSize: small)]
        let out = try await SkeletonVideoExporter.export(url: smallClip, analyses: nobodyThere) { _ in }
        if let original = Bitmap(await videoFrame(of: smallClip, at: 0.2, asPlayed: true)),
           let copied = Bitmap(await videoFrame(of: out, at: 0.2, asPlayed: true)) {
            check(SkeletonVideoExporter.hasPlainColours(primaries: plainLabels.primaries, transfer: plainLabels.transfer)
                  && copied.isClose(to: original, at: backgroundPoints + [(0.35, 0.3)], within: 3),
                  "一般色彩的影片：沒有骨架的畫面照原樣使用，顏色完全不變")
        } else { check(false, "一般色彩的影片：骨架影片讀得回來") }
        try? fm.removeItem(at: out)
    } catch { check(false, "一般色彩的影片：\(error)") }

    // ── The rules themselves ──
    let bt709 = kCMFormatDescriptionColorPrimaries_ITU_R_709_2 as String, curve709 = kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String
    let bt2020 = kCMFormatDescriptionColorPrimaries_ITU_R_2020 as String
    func plainColours(_ primaries: String?, _ transfer: String?) -> Bool {
        SkeletonVideoExporter.hasPlainColours(primaries: primaries, transfer: transfer)
    }
    check(plainColours(nil, nil) && plainColours(bt709, curve709) && plainColours(bt709, nil) && plainColours(nil, curve709),
          "色彩規則：沒有標示或標示 BT.709 算一般色彩（App 錄的片段）")
    check(!plainColours(bt2020, kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String)
          && !plainColours(bt2020, kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String)
          && !plainColours(kCMFormatDescriptionColorPrimaries_P3_D65 as String, curve709)
          && !plainColours(bt2020, curve709),
          "色彩規則：HDR（HLG、PQ）與廣色域不算，每一張都要重畫")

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

    // A stored frame that is not what is shown. Positions are measured from the
    // bottom-left corner of the stored frame, as the frame is handled when drawing.
    func near(_ point: CGPoint, _ x: CGFloat, _ y: CGFloat) -> Bool { abs(point.x - x) < 0.01 && abs(point.y - y) < 0.01 }
    func whole(_ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: 0, y: 0, width: w, height: h) }
    check(own.frameTransform(forFrameShowing: whole(1080, 1920)).isIdentity
          && ownWide.frameTransform(forFrameShowing: whole(1920, 1080)).isIdentity
          && turned.frameTransform(forFrameShowing: whole(1920, 1080)) == turned.frameTransform,
          "一般的影片（正方形像素、整張都顯示）：規則和原來完全一樣，App 錄的片段照樣不重畫")
    let wideDV = layout(853.3333, 480).frameTransform(forFrameShowing: whole(720, 480))
    check(near(CGPoint.zero.applying(wideDV), 0, 0) && near(CGPoint(x: 720, y: 480).applying(wideDV), 852, 480),
          "像素是寬的影片：存的 720×480 拉成 852×480")
    let trimmed = layout(1200, 680).frameTransform(forFrameShowing: CGRect(x: 60, y: 30, width: 1200, height: 680))
    check(near(CGPoint(x: 60, y: 30).applying(trimmed), 0, 0) && near(CGPoint(x: 1260, y: 710).applying(trimmed), 1200, 680),
          "外圍有一圈不顯示的邊：只取顯示的那一塊")
    // Stored 1440×1080 with wide pixels and a quarter-turn flag: the stored frame's
    // top-left corner is the shown picture's top-right, its bottom-right the bottom-left.
    let wideAndTurned = turned.frameTransform(forFrameShowing: whole(1440, 1080))
    check(near(CGPoint(x: 0, y: 1080).applying(wideAndTurned), 1080, 1920) && near(CGPoint(x: 1440, y: 0).applying(wideAndTurned), 0, 0),
          "像素是寬的、又帶旋轉標記：先拉寬再轉正")
}
