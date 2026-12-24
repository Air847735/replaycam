import AVFoundation

/// The facts about a camera format that matter when choosing one.
nonisolated struct CaptureFormatCandidate: Equatable {
    let width: Int
    let height: Int
    let minFrameRate: Double
    let maxFrameRate: Double
    /// Plain 8-bit video (not 10-bit HDR). We convert to BGRA/JPEG anyway.
    let is8Bit: Bool

    var pixels: Int { width * height }

    func supports(fps: Int) -> Bool {
        minFrameRate <= Double(fps) && Double(fps) <= maxFrameRate
    }
}

nonisolated extension CaptureFormatCandidate {
    init(format: AVCaptureDevice.Format) {
        let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        let ranges = format.videoSupportedFrameRateRanges
        let subType = CMFormatDescriptionGetMediaSubType(format.formatDescription)
        self.init(
            width: Int(dims.width),
            height: Int(dims.height),
            minFrameRate: ranges.map(\.minFrameRate).min() ?? 0,
            maxFrameRate: ranges.map(\.maxFrameRate).max() ?? 0,
            is8Bit: subType == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                 || subType == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        )
    }
}

nonisolated extension CaptureFormatCandidate {
    /// Everything the camera on one side of this device can do; empty if there is none.
    static func all(of position: AVCaptureDevice.Position) -> [CaptureFormatCandidate] {
        let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
        return camera?.formats.map(CaptureFormatCandidate.init(format:)) ?? []
    }
}

/// Chooses a camera format for high-frame-rate capture.
///
/// Every frame is JPEG-encoded on the CPU and kept in memory, so resolution must
/// stay at 1080p or below: a 4K format at 60/120 fps cannot be encoded in real
/// time (frames get dropped) and fills memory several times faster.
nonisolated enum CaptureFormatPicker {
    static let maxPixels = 1920 * 1080
    static let minPixels = 1280 * 720

    /// Index of the best format that can really run at `fps`, or nil if none can.
    static func bestIndex(for fps: Int, in formats: [CaptureFormatCandidate]) -> Int? {
        let usable = formats.enumerated().filter { _, f in
            f.supports(fps: fps) && f.pixels <= maxPixels && f.pixels >= minPixels
        }
        // Prefer: 8-bit, then the most pixels (closest to 1080p), then the format
        // whose top speed is closest to what we need (least sensor binning),
        // then the earliest in the device's own list.
        let best = usable.min { a, b in
            if a.element.is8Bit != b.element.is8Bit { return a.element.is8Bit }
            if a.element.pixels != b.element.pixels { return a.element.pixels > b.element.pixels }
            if a.element.maxFrameRate != b.element.maxFrameRate {
                return a.element.maxFrameRate < b.element.maxFrameRate
            }
            return a.offset < b.offset
        }
        return best?.offset
    }

    /// Frame rates to try, in order, when the requested one is not available.
    static func fallbackChain(for requested: Int) -> [Int] {
        [120, 60, 30].filter { $0 <= max(requested, 30) }
    }

    /// The format + frame rate to use: the requested rate if a suitable format
    /// exists, otherwise the next lower one. `index == nil` means "keep the
    /// session's default format" (always the case for 30 fps).
    static func resolve(requestedFPS: Int, formats: [CaptureFormatCandidate]) -> (index: Int?, fps: Int) {
        for fps in fallbackChain(for: requestedFPS) where fps > 30 {
            if let index = bestIndex(for: fps, in: formats) { return (index, fps) }
        }
        return (nil, 30)
    }

    /// The frame rates worth offering: those that at least one of the cameras can
    /// really do — or all of them, if nothing is known about the cameras.
    static func offeredRates(cameras: [[CaptureFormatCandidate]]) -> [Int] {
        let known = cameras.filter { !$0.isEmpty }
        return [30, 60, 120].filter { rate in
            known.isEmpty || known.contains { resolve(requestedFPS: rate, formats: $0).fps == rate }
        }
    }

    /// The longest delay that can be chosen at a given frame rate.
    static func longestDelay(for fps: Int) -> TimeInterval { min(30, bufferSeconds(for: fps)) }

    /// How many seconds of frames to keep in memory at a given frame rate.
    static func bufferSeconds(for fps: Int) -> TimeInterval {
        switch fps {
        case 120: return 20
        case 60:  return 30
        default:  return 35
        }
    }
}
