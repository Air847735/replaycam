import AVFoundation
import UIKit

nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var checks = 0

func check(_ cond: @autoclosure () -> Bool, _ msg: String) {
    checks += 1
    if cond() { print("  ✅ \(msg)") } else { failures += 1; print("  ❌ \(msg)") }
}

// Same helper the app defines in ContentView.swift (not compiled into the harness).
extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

/// A black frame with a white vertical bar whose x-position encodes time (0...1).
func makeFrameJPEG(progress: Double, size: CGSize = CGSize(width: 1080, height: 1920)) -> Data {
    let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
    let img = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
        UIColor.black.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
        UIColor.white.setFill()
        ctx.fill(CGRect(x: CGFloat(progress) * (size.width - 40), y: 0, width: 40, height: size.height))
    }
    return img.jpegData(compressionQuality: 0.6)!
}

struct DecodedSample {
    let pts: Double
    /// Bar position (0...1) read from the middle row, nil if no bar there.
    let barProgress: Double?
    let width: Int, height: Int
    /// Whether the row 5% from the top contains any bright pixel.
    let topRowBright: Bool
    /// Green value at the probe point (normalised x,y from top-left), if requested.
    let probe: Int?
}

/// Reads every video frame of a file: its timestamp and what is drawn in it.
func readSamples(url: URL, probeAt: CGPoint? = nil) async throws -> (samples: [DecodedSample], duration: Double, nominalFPS: Float) {
    let asset = AVURLAsset(url: url)
    let duration = try await asset.load(.duration).seconds
    let track = try await asset.loadTracks(withMediaType: .video).first!
    let nominal = try await track.load(.nominalFrameRate)
    let reader = try AVAssetReader(asset: asset)
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    reader.add(out); reader.startReading()
    var result: [DecodedSample] = []
    while let sb = out.copyNextSampleBuffer() {
        let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { continue }
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
        let row = base + (h / 2) * bpr
        var sum = 0.0, n = 0.0
        for x in 0..<w where row[x * 4 + 1] > 128 { sum += Double(x); n += 1 }
        let top = base + (h / 20) * bpr
        var topBright = false
        for x in 0..<w where top[x * 4 + 1] > 128 { topBright = true; break }
        var probe: Int? = nil
        if let p = probeAt {
            let px = min(w - 1, Int(p.x * Double(w))), py = min(h - 1, Int(p.y * Double(h)))
            probe = Int(base[py * bpr + px * 4 + 1])
        }
        CVPixelBufferUnlockBaseAddress(pb, .readOnly)
        let barW = 40.0 * Double(w) / 1080.0
        let progress: Double? = n > 0 ? (sum / n - barW / 2) / (Double(w) - barW) : nil
        result.append(DecodedSample(pts: pts, barProgress: progress, width: w, height: h,
                                    topRowBright: topBright, probe: probe))
    }
    result.sort { $0.pts < $1.pts }
    return (result, duration, nominal)
}

/// Runs `op`, but gives up after `seconds` and returns nil (= it hung).
func withTimeout<T: Sendable>(_ seconds: Double, _ op: @escaping @Sendable () async -> T) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { await op() }
        group.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
        let first = await group.next()!
        group.cancelAll()
        return first
    }
}
