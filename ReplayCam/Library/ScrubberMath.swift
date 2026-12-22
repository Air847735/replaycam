import CoreGraphics

/// The arithmetic behind the player's thumbnail scrubber, kept apart from the
/// view so it can be tested without any UI.
nonisolated enum ScrubberMath {

    /// Evenly spaced times for `count` thumbnails over a clip `duration` seconds
    /// long: the first at 0, the last at the very end.
    static func thumbnailTimes(duration: Double, count: Int) -> [Double] {
        guard count > 1, duration > 0 else { return [] }
        return (0..<count).map { duration * Double($0) / Double(count - 1) }
    }

    /// Fraction of the clip that has played; 0 while the duration is unknown.
    static func progress(time: Double, duration: Double) -> Double {
        duration > 0 ? time / duration : 0
    }

    /// Where the playhead sits on a strip `width` wide, kept inside the strip.
    static func playheadX(progress: Double, width: CGFloat) -> CGFloat {
        (CGFloat(progress) * width).clamped(to: 0...max(0, width - 3))
    }

    /// The time a touch at `x` on the strip points to.
    static func time(atX x: CGFloat, width: CGFloat, duration: Double) -> Double {
        guard width > 0 else { return 0 }
        return Double((x / width).clamped(to: 0...1)) * duration
    }

    /// Which of `count` thumbnails shows the picture at `time`.
    static func thumbnailIndex(time: Double, duration: Double, count: Int) -> Int? {
        guard count > 0, duration > 0 else { return nil }
        let progress = (time / duration).clamped(to: 0...1)
        return Int(progress * Double(count - 1)).clamped(to: 0...(count - 1))
    }

    /// Horizontal offset of the preview bubble from the strip's centre, keeping
    /// the bubble inside the strip.
    static func previewOffsetX(dragX: CGFloat, width: CGFloat) -> CGFloat {
        let half: CGFloat = 30
        return dragX.clamped(to: half...max(half, width - half)) - width / 2
    }
}
