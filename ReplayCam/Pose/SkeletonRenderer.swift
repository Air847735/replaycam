import CoreGraphics
import CoreImage
import CoreVideo
import SwiftUI

nonisolated extension BodySide {
    /// On screen and in exported videos.
    var color: Color {
        switch self {
        case .left:   return Theme.leftSide
        case .right:  return Theme.rightSide
        case .center: return Theme.midline
        }
    }
}

/// Draws a pose's skeleton on top of a video frame (for the exported video).
/// No video reading or writing here.
nonisolated enum SkeletonRenderer {
    /// Bone width and joint-dot radius, in pixels, on a picture whose shorter side
    /// is `referenceShortSide`. Other sizes get proportionally thicker or thinner
    /// strokes, so the skeleton looks the same on a video of any resolution.
    static let lineWidth: CGFloat = 4
    static let jointRadius: CGFloat = 5
    static let referenceShortSide: CGFloat = 1080

    /// How much to scale the strokes for a picture of `size`. Never below a
    /// quarter, so bones stay at least one pixel wide on a very small video.
    static func strokeScale(for size: CGSize) -> CGFloat {
        max(0.25, min(size.width, size.height) / referenceShortSide)
    }

    /// Created once and re-used. Building a CIContext is expensive (it sets up GPU
    /// state); doing it for every frame made skeleton export far slower than needed.
    private static let ciContext = CIContext()

    /// A new `outputSize` pixel buffer holding `source` with the skeleton of
    /// `pose` drawn over it (no skeleton when `pose` is nil). Returns nil if the
    /// buffer cannot be created.
    ///
    /// `frameTransform` is what `SkeletonFrameLayout` gives for this frame: it
    /// turns a stored frame upright and scales it to `outputSize`. With the
    /// identity (the app's own clips) the frame is used as it is.
    static func render(_ pose: PoseResult?,
                       onto source: CVImageBuffer,
                       outputSize: CGSize,
                       frameTransform: CGAffineTransform = .identity) -> CVPixelBuffer? {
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
        let output = CGRect(origin: .zero, size: outputSize)
        var ciImage = CIImage(cvPixelBuffer: source)
        var extent = ciImage.extent
        if !frameTransform.isIdentity {
            ciImage = ciImage.transformed(by: frameTransform)
            extent = output
        }
        if let cgImg = ciContext.createCGImage(ciImage, from: extent) {
            ctx.draw(cgImg, in: output)
        }

        if let pose {
            // Flip the coordinate system (CoreGraphics origin is bottom-left, video is top-left).
            ctx.translateBy(x: 0, y: outputSize.height)
            ctx.scaleBy(x: 1, y: -1)
            draw(pose, in: ctx, size: outputSize)
        }

        return outBuffer
    }

    /// Draws the skeleton into a context whose origin is top-left and which is
    /// `size` large: bones first, then a dot on each joint.
    static func draw(_ pose: PoseResult, in ctx: CGContext, size: CGSize) {
        let kps = pose.keypoints
        let scale = strokeScale(for: size)

        func pt(_ kp: Keypoint) -> CGPoint {
            CGPoint(x: kp.x * size.width, y: kp.y * size.height)
        }

        for (a, b) in Skeleton.edges {
            let ka = kps[a.rawValue], kb = kps[b.rawValue]
            guard ka.confidence >= Skeleton.minimumConfidence,
                  kb.confidence >= Skeleton.minimumConfidence else { continue }
            ctx.setStrokeColor(color(for: Skeleton.side(of: a, b)))
            ctx.setLineWidth(lineWidth * scale)
            ctx.move(to: pt(ka))
            ctx.addLine(to: pt(kb))
            ctx.strokePath()
        }

        for kp in kps {
            guard kp.confidence >= Skeleton.minimumConfidence else { continue }
            let p = pt(kp)
            let r = jointRadius * scale
            ctx.setFillColor(UIColor.white.withAlphaComponent(0.9).cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        }
    }

    private static func color(for side: BodySide) -> CGColor {
        UIColor(side.color).withAlphaComponent(0.9).cgColor
    }
}
