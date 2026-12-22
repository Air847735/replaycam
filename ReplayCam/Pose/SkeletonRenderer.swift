import CoreGraphics
import CoreImage
import CoreVideo
import UIKit

/// Draws a pose's skeleton on top of a video frame (for the exported video).
/// No video reading or writing here.
nonisolated enum SkeletonRenderer {
    static let lineWidth: CGFloat = 4
    static let jointRadius: CGFloat = 5

    /// Created once and re-used. Building a CIContext is expensive (it sets up GPU
    /// state); doing it for every frame made skeleton export far slower than needed.
    private static let ciContext = CIContext()

    /// A new `outputSize` pixel buffer holding `source` with the skeleton of
    /// `pose` drawn over it. Returns nil if the buffer cannot be created.
    static func render(_ pose: PoseResult,
                       onto source: CVImageBuffer,
                       outputSize: CGSize) -> CVPixelBuffer? {
        var outBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(outputSize.width),
            kCVPixelBufferHeightKey as String: Int(outputSize.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault,
                                  Int(outputSize.width), Int(outputSize.height),
                                  kCVPixelFormatType_32BGRA, attrs as CFDictionary,
                                  &outBuffer) == kCVReturnSuccess,
              let outBuffer else { return nil }

        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(outBuffer, [])
        defer {
            CVPixelBufferUnlockBaseAddress(outBuffer, [])
            CVPixelBufferUnlockBaseAddress(source, .readOnly)
        }

        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(outBuffer),
            width: Int(outputSize.width),
            height: Int(outputSize.height),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(outBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        // The video frame first.
        let ciImage = CIImage(cvPixelBuffer: source)
        if let cgImg = ciContext.createCGImage(ciImage, from: ciImage.extent) {
            ctx.draw(cgImg, in: CGRect(origin: .zero, size: outputSize))
        }

        // Flip the coordinate system (CoreGraphics origin is bottom-left, video is top-left).
        ctx.translateBy(x: 0, y: outputSize.height)
        ctx.scaleBy(x: 1, y: -1)
        draw(pose, in: ctx, size: outputSize)

        return outBuffer
    }

    /// Draws the skeleton into a context whose origin is top-left and which is
    /// `size` large: bones first, then a dot on each joint.
    static func draw(_ pose: PoseResult, in ctx: CGContext, size: CGSize) {
        let kps = pose.keypoints

        func pt(_ kp: Keypoint) -> CGPoint {
            CGPoint(x: kp.x * size.width, y: kp.y * size.height)
        }

        for (a, b) in Skeleton.edges {
            let ka = kps[a.rawValue], kb = kps[b.rawValue]
            guard ka.confidence >= Skeleton.minimumConfidence,
                  kb.confidence >= Skeleton.minimumConfidence else { continue }
            ctx.setStrokeColor(color(for: Skeleton.side(of: a, b)))
            ctx.setLineWidth(lineWidth)
            ctx.move(to: pt(ka))
            ctx.addLine(to: pt(kb))
            ctx.strokePath()
        }

        for kp in kps {
            guard kp.confidence >= Skeleton.minimumConfidence else { continue }
            let p = pt(kp)
            let r = jointRadius
            ctx.setFillColor(UIColor.white.withAlphaComponent(0.9).cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        }
    }

    private static func color(for side: BodySide) -> CGColor {
        switch side {
        case .left:   return UIColor(red: 0.2, green: 0.8, blue: 1.0, alpha: 0.9).cgColor
        case .right:  return UIColor(red: 1.0, green: 0.5, blue: 0.1, alpha: 0.9).cgColor
        case .center: return UIColor.yellow.withAlphaComponent(0.9).cgColor
        }
    }
}
