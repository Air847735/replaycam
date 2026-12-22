import UIKit
import CoreVideo

nonisolated extension UIImage {
    /// Decodes the image off the main thread so showing it costs nothing there.
    ///
    /// Images no larger than `maxDimension` pixels are decoded as they are — no
    /// redraw, no resampling. Larger ones are decoded straight to the smaller size.
    /// (The previous helper redrew every frame at the screen's 3x scale, turning a
    /// 1080×1920 frame into a 1620×2880 bitmap: more work and memory, no more detail.)
    func decodedForDisplay(maxDimension: CGFloat) -> UIImage? {
        let longest = max(size.width, size.height) * scale
        guard longest > maxDimension else { return preparingForDisplay() ?? self }
        let ratio = maxDimension / longest
        let target = CGSize(width: (size.width * scale * ratio).rounded(),
                            height: (size.height * scale * ratio).rounded())
        return preparingThumbnail(of: target) ?? self
    }

    /// A BGRA pixel buffer the same size as the image.
    func toPixelBuffer() -> CVPixelBuffer? {
        toPixelBuffer(fitting: size)
    }

    /// Draws the image into a new BGRA pixel buffer of exactly `target` pixels.
    ///
    /// The picture is scaled to fit and centred on black, never stretched — so a
    /// frame recorded in the other orientation (phone rotated mid-clip) keeps its
    /// proportions. Decodes and scales in a single pass.
    func toPixelBuffer(fitting target: CGSize) -> CVPixelBuffer? {
        let w = Int(target.width), h = Int(target.height)
        guard w > 0, h > 0, size.width > 0, size.height > 0 else { return nil }
        let attrs: CFDictionary = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ] as CFDictionary

        var buffer: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs, &buffer) == kCVReturnSuccess,
              let pb = buffer else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }

        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pb),
            width: w, height: h,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }

        // Same shape (within 1%): fill the whole frame. Otherwise fit inside it.
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        let sourceAspect = size.width / size.height
        let targetAspect = CGFloat(w) / CGFloat(h)
        var rect = full
        if abs(sourceAspect - targetAspect) / targetAspect > 0.01 {
            let scale = min(CGFloat(w) / size.width, CGFloat(h) / size.height)
            let fitted = CGSize(width: size.width * scale, height: size.height * scale)
            rect = CGRect(x: (CGFloat(w) - fitted.width) / 2, y: (CGFloat(h) - fitted.height) / 2,
                          width: fitted.width, height: fitted.height)
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(full)
        }

        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        draw(in: rect)
        UIGraphicsPopContext()

        return pb
    }
}
