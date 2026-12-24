import SwiftUI

/// The film strip with a handle on each side of the chosen stretch, like the one for
/// trimming a video in Photos.
///
/// Drag a handle to change where the stretch begins or ends, drag inside it to look
/// for a moment, touch outside it to bring the nearer handle there. The rules are in
/// `RangeStripMath.swift`.
struct RangeStrip<Playback: RangePlayback>: View {
    @ObservedObject var playback: Playback
    var isMirrored = false
    /// Up to where the footage is ready, if the rest is still being worked on.
    var readyUntil: Double?
    /// Says where a moment is, for VoiceOver.
    let spokenTime: (Double) -> String

    @State private var drag: RangeStripDrag?

    var body: some View {
        GeometryReader { geo in
            let layout = RangeStripLayout(width: geo.size.width, duration: playback.duration)
            let height = geo.size.height
            let left = layout.x(of: playback.range.lowerBound), right = layout.x(of: playback.range.upperBound)

            ZStack(alignment: .topLeading) {
                FilmPictures(pictures: playback.stripPictures, layout: layout, height: height, isMirrored: isMirrored)

                // What will not be saved is dimmed.
                Group {
                    Color.black.opacity(0.62)
                        .frame(width: max(0, left - layout.handleWidth))
                        .offset(x: layout.handleWidth)
                    Color.black.opacity(0.62)
                        .frame(width: max(0, layout.width - layout.handleWidth - right))
                        .offset(x: right)
                    // Nor what is not ready yet.
                    if let readyUntil {
                        let edge = max(left, layout.x(of: readyUntil))
                        Color.black.opacity(0.62)
                            .frame(width: max(0, right - edge))
                            .offset(x: edge)
                    }
                }

                RangeFrame(left: left, right: right, handleWidth: layout.handleWidth)
                    .fill(Theme.accent, style: FillStyle(eoFill: true))
                    .frame(width: layout.width, height: height)
                handleMark("chevron.compact.left", x: left - layout.handleWidth / 2, height: height)
                handleMark("chevron.compact.right", x: right + layout.handleWidth / 2, height: height)

                Capsule()
                    .fill(.white)
                    .frame(width: 4, height: height + 8)
                    .shadow(color: .black.opacity(0.5), radius: 2)
                    .offset(x: layout.x(of: playback.position) - 2, y: -4)
            }
            .contentShape(Rectangle())
            .onDrag { touch in
                let current: RangeStripDrag
                if let drag {
                    current = drag
                } else {
                    current = RangeStripDrag(touchX: touch.startLocation.x, range: playback.range, layout: layout)
                    drag = current
                    playback.beginDrag(current.part)
                }
                playback.drag(current.part, to: current.time(atX: touch.location.x, layout: layout))
            } ended: {
                if let drag { playback.endDrag(drag.part) }
                drag = nil
            }
            .overlay { spokenParts(layout: layout, height: height) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: drag?.part) { _, new in new != nil }
        // The end of the footage, or the shortest stretch: the handle stops moving.
        .sensoryFeedback(.impact(weight: .medium), trigger: isAtLimit) { _, new in new && drag != nil }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func handleMark(_ icon: String, x: CGFloat, height: CGFloat) -> some View {
        Image(systemName: icon)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(Theme.onAccent)
            .position(x: x, y: height / 2)
    }

    private var isAtLimit: Bool {
        switch drag?.part {
        case .start: return playback.range.lowerBound <= playback.limits.lowerBound
        case .end:   return playback.range.upperBound >= playback.limits.upperBound
        default:     return false
        }
    }

    // MARK: - VoiceOver

    /// The three things a finger can move, each as its own adjustable element.
    private func spokenParts(layout: RangeStripLayout, height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            spokenPart(.start, "選取範圍的開頭", value: playback.range.lowerBound, layout: layout)
            spokenPart(.end, "選取範圍的結尾", value: playback.range.upperBound, layout: layout)
            spokenPart(.playhead, "播放位置", value: playback.position, layout: layout)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func spokenPart(_ part: RangeStripPart, _ label: String, value: Double,
                            layout: RangeStripLayout) -> some View {
        Color.clear
            .frame(width: Theme.touchSize)
            .offset(x: layout.x(of: value) - Theme.touchSize / 2)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(spokenTime(value))
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 0.5 : -0.5
                playback.beginDrag(part)
                playback.drag(part, to: value + step)
                playback.endDrag(part)
            }
    }
}

/// The line under a range strip: where the chosen stretch begins, how long it is, and
/// where it ends. A wide layout has the two moments beside the strip (`RangeEdgeText`).
struct RangeCaption<Playback: RangePlayback>: View {
    @ObservedObject var playback: Playback
    /// While all of it is chosen, say how long that is instead of "選了".
    var tellsWhole = false
    /// Said instead of how long it is.
    var note: String?
    /// How a moment is written.
    let momentText: (Double) -> String

    var body: some View {
        let length = TimeFormat.exact(playback.range.upperBound - playback.range.lowerBound)
        HStack {
            RangeEdgeText(playback: playback, edge: .start, momentText: momentText)
            Spacer()
            if let note {
                Text(note)
            } else if tellsWhole, playback.range == playback.limits {
                Text("共 \(length)")
            } else {
                Text("選了 \(length)").fontWeight(.semibold).foregroundStyle(Theme.accent)
            }
            Spacer()
            RangeEdgeText(playback: playback, edge: .end, momentText: momentText)
        }
        .timeScaleStyle()
    }
}

/// When the chosen stretch begins or ends.
struct RangeEdgeText<Playback: RangePlayback>: View {
    @ObservedObject var playback: Playback
    let edge: RangeStripPart
    let momentText: (Double) -> String

    var body: some View {
        Text(momentText(edge == .start ? playback.range.lowerBound : playback.range.upperBound))
            .minimumScaleFactor(0.8)
            .timeScaleStyle()
    }
}

extension View {
    /// The small print of a time strip.
    func timeScaleStyle() -> some View {
        self
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .foregroundStyle(Theme.videoInkSoft)
            .lineLimit(1)
    }

    /// The scale of a strip in a wide layout: `start` and `end` at its two sides.
    func timeScale(@ViewBuilder start: () -> some View, @ViewBuilder end: () -> some View) -> some View {
        HStack(spacing: 0) {
            start().frame(width: 62, alignment: .trailing)
            self
            end().frame(width: 62, alignment: .leading)
        }
    }
}

/// The frame round the chosen stretch: a thin line above and below it, and a wide
/// handle on both sides. Fill it with the even-odd rule.
private struct RangeFrame: Shape {
    let left: CGFloat, right: CGFloat, handleWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        let outer = CGRect(x: left - handleWidth, y: 0, width: right - left + 2 * handleWidth, height: rect.height)
        let inner = CGRect(x: left, y: 3, width: max(0, right - left), height: rect.height - 6)
        var path = Path(roundedRect: outer, cornerRadius: 9)
        path.addRoundedRect(in: inner, cornerSize: CGSize(width: 2, height: 2))
        return path
    }
}

/// The pictures of a film strip, each as wide as the time it stands for, on a dark
/// track. Where there is no footage the track stays empty.
struct FilmPictures: View {
    let pictures: [StripPicture]
    let layout: RangeStripLayout
    let height: CGFloat
    var isMirrored = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.videoFill
            ForEach(pictures) { picture in
                let left = layout.x(of: picture.start) - layout.handleWidth
                let right = layout.x(of: picture.end) - layout.handleWidth
                FilmPicture(image: picture.image, width: right - left, height: height, isMirrored: isMirrored)
                    .offset(x: left)
            }
        }
        .frame(width: layout.trackWidth, height: height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .offset(x: layout.handleWidth)
        .accessibilityHidden(true)
    }
}

/// One picture, filling the space it is given.
struct FilmPicture: View {
    let image: UIImage
    let width: CGFloat
    let height: CGFloat
    var isMirrored = false

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .scaleEffect(x: isMirrored ? -1 : 1, y: 1)
            // Half a point wider, so no gap shows between two pictures.
            .frame(width: max(0, width) + 0.5, height: height)
            .clipped()
    }
}
