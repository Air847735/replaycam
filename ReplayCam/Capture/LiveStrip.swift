import SwiftUI

/// The film strip while the camera is running: the footage in the buffer, sliding to
/// the left as time passes. Its right end is now. At the start it fills up from there.
///
/// It is laid out exactly like the `RangeStrip` that takes its place in a replay, so
/// nothing jumps when one turns into the other.
struct LiveStrip: View {
    @ObservedObject var film: LiveFilmstrip
    /// Length of time the strip stands for, in seconds.
    let window: Double
    /// True while no frames are arriving: the strip stands still.
    let isPaused: Bool
    var isMirrored = false
    /// How far behind the big picture runs.
    let delay: Double
    /// What the quick save would take, in seconds before now.
    let saveSpan: ClosedRange<Double>

    var body: some View {
        GeometryReader { geo in
            let layout = RangeStripLayout(width: geo.size.width, duration: window)
            let height = geo.size.height
            let perSecond = window > 0 ? layout.trackWidth / window : 0

            ZStack(alignment: .topLeading) {
                Theme.videoFill
                    .overlay(alignment: .topLeading) {
                        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: isPaused || film.pictures.isEmpty)) { _ in
                            let now = CaptureClock.now
                            FilmRow(pictures: film.pictures.map(\.image), times: film.pictures.map(\.time),
                                    footageStart: film.footageStart, perSecond: perSecond,
                                    height: height, isMirrored: isMirrored)
                                .equatable()
                                .offset(x: layout.trackWidth - (now - (film.pictures.last?.time ?? now)) * perSecond)
                        }
                    }
                    .frame(width: layout.trackWidth, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .offset(x: layout.handleWidth)

                // What the quick save would take.
                let left = layout.x(of: window - saveSpan.upperBound), right = layout.x(of: window - saveSpan.lowerBound)
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: max(0, right - left), height: 4)
                    .offset(x: left, y: height - 4)
                    .animation(.easeOut(duration: 0.2), value: right)

                // The moment on the big picture.
                Capsule()
                    .fill(.white)
                    .frame(width: 4, height: height + 8)
                    .shadow(color: .black.opacity(0.5), radius: 2)
                    .offset(x: layout.x(of: window - delay) - 2, y: -4)
            }
            .contentShape(Rectangle())
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// The pictures side by side, each as wide as the time until the next one. x = 0 is
/// the time of the newest picture, which goes on to the right as far as needed.
private struct FilmRow: View, Equatable {
    let pictures: [UIImage]
    let times: [TimeInterval]
    let footageStart: TimeInterval?
    let perSecond: CGFloat
    let height: CGFloat
    let isMirrored: Bool

    static func == (a: FilmRow, b: FilmRow) -> Bool {
        a.times == b.times && a.footageStart == b.footageStart && a.perSecond == b.perSecond
            && a.height == b.height && a.isMirrored == b.isMirrored
    }

    var body: some View {
        let newest = times.last ?? 0
        ZStack(alignment: .topLeading) {
            ForEach(Array(times.enumerated()), id: \.element) { i, time in
                let start = max(time, footageStart ?? time)
                // The next picture is due after about as long as between the last two.
                let end = i + 1 < times.count ? times[i + 1] : newest + 4
                if end > start {
                    FilmPicture(image: pictures[i], width: (end - start) * perSecond, height: height, isMirrored: isMirrored)
                        .offset(x: (start - newest) * perSecond)
                }
            }
        }
    }
}

/// The tag above the strip that says how far behind the big picture runs. Pull it
/// left or right to change that.
struct DelayMarker: View {
    @Binding var delay: Double
    let limits: ClosedRange<Double>
    /// Length of time the strip stands for, in seconds.
    let window: Double
    /// How close the tag may come to the ends of the strip.
    var margins = (left: CGFloat(16), right: CGFloat(16))

    static let width: CGFloat = 132
    private static let tagHeight: CGFloat = 32
    @State private var pulledFrom: Double?

    var body: some View {
        GeometryReader { geo in
            let layout = RangeStripLayout(width: geo.size.width, duration: window)
            let x = layout.x(of: window - delay)
            let half = Self.width / 2, first = half + margins.left
            let center = x.clamped(to: first...max(first, geo.size.width - half - margins.right))

            // Joins the tag to the white line on the strip.
            Rectangle()
                .fill(.white)
                .frame(width: 4, height: geo.size.height)
                .offset(x: x - 2, y: geo.size.height / 2)

            tag
                .frame(width: Self.width, height: geo.size.height)
                .contentShape(Rectangle())
                .offset(x: center - half)
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .onChanged { touch in
                            let from = pulledFrom ?? delay
                            pulledFrom = from
                            let time = layout.time(atX: layout.x(of: window - from) + touch.translation.width)
                            delay = CaptureScreenMath.delay(atStripTime: time, window: window, limits: limits)
                        }
                        .onEnded { _ in pulledFrom = nil }
                )
                .animation(.easeOut(duration: 0.12), value: delay)
        }
        .sensoryFeedback(.selection, trigger: delay)
        .accessibilityElement()
        .accessibilityLabel("延遲")
        .accessibilityValue("\(Int(delay)) 秒")
        .accessibilityAdjustableAction { direction in
            delay = (delay + (direction == .increment ? 1 : -1)).clamped(to: limits)
        }
    }

    private var tag: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.left").opacity(delay < limits.upperBound ? 0.6 : 0.2)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("延遲").font(.system(size: 14, weight: .semibold))
                Text("\(Int(delay))").font(.timeFigures(21))
                Text("秒").font(.system(size: 14, weight: .semibold))
            }
            .fixedSize()
            Image(systemName: "chevron.right").opacity(delay > limits.lowerBound ? 0.6 : 0.2)
        }
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(Theme.navy)
        .frame(width: Self.width, height: Self.tagHeight)
        .background(.white, in: Capsule())
        .scaleEffect(pulledFrom == nil ? 1 : 1.08)
        .animation(.easeOut(duration: 0.15), value: pulledFrom == nil)
    }
}
