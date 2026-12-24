import SwiftUI

/// One angle or speed over the length of the clip, as a line from the left edge (the
/// beginning) to the right edge (the end). Interrupted where the joint was not recognised.
struct ReadingCurve: Shape {
    let series: ReadingSeries
    let scale: ReadingScale
    /// Length of the clip in seconds.
    let duration: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        var run: Int?
        for point in series.points {
            let place = Self.place(of: point, scale: scale, duration: duration, in: rect)
            if point.run != run { path.move(to: place) }
            // Also right after a move, so that a single recognised frame shows as a dot.
            path.addLine(to: place)
            run = point.run
        }
        return path
    }

    static func place(of point: ReadingSeries.Point, scale: ReadingScale, duration: Double, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * (duration > 0 ? point.time / duration : 0),
                y: rect.maxY - rect.height * scale.height(of: point.value))
    }
}

/// The curves of one row, left and right together, with the white line at the moment on
/// screen. As wide as the pictures of the film strip above it, so both share one time axis.
/// Dragging looks for a moment, like on the strip.
struct ReadingChart: View {
    @ObservedObject var playback: ClipPlayer
    @ObservedObject var analysis: PoseAnalysis
    let row: ReadingRow

    @State private var isDragging = false

    var body: some View {
        let scale = analysis.curves.scale(for: row)
        // The left side is drawn last, over the right one.
        let sides = row.readings.reversed().map { (series: analysis.curves[$0], color: $0.joint.side.color) }
        GeometryReader { geo in
            let area = CGRect(origin: .zero, size: geo.size)
            ZStack(alignment: .topLeading) {
                ForEach(scale.lines, id: \.self) { value in
                    Rectangle().fill(.white.opacity(0.14)).frame(height: 1).offset(y: y(value, scale, area))
                }
                ForEach(Array(sides.enumerated()), id: \.offset) { _, side in
                    ReadingCurve(series: side.series, scale: scale, duration: playback.duration)
                        .stroke(side.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                // Outside the chosen stretch, like on the strip. A little wider than the
                // chart: the lines have round ends.
                Color.black.opacity(0.62).frame(width: x(playback.range.lowerBound, area) + 2).offset(x: -2)
                    .opacity(playback.range.lowerBound > 0 ? 1 : 0)
                Color.black.opacity(0.62).frame(width: max(0, area.width - x(playback.range.upperBound, area)) + 2)
                    .offset(x: x(playback.range.upperBound, area))
                    .opacity(playback.range.upperBound < playback.duration ? 1 : 0)
                // Over the lines, so that they stay readable.
                ForEach(scale.lines, id: \.self) { value in
                    Text(row.measure.mark(value))
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.videoInkSoft)
                        .padding(.trailing, 3)
                        .background(.black.opacity(0.45))
                        .offset(y: y(value, scale, area) - 14)
                }
                // Not before the end of the analysis: until then they would jump about.
                ForEach(Array(sides.enumerated()), id: \.offset) { _, side in
                    if analysis.isFinished, let extent = side.series.extent(in: playback.range) {
                        dot(at: extent.smallest, side.color, scale, area)
                        dot(at: extent.largest, side.color, scale, area)
                    }
                }
                Capsule().fill(.white).frame(width: 2, height: area.height)
                    .offset(x: x(playback.position, area) - 1)
            }
            .contentShape(Rectangle())
            .onDrag { touch in
                if !isDragging { isDragging = true; playback.beginDrag(.playhead) }
                playback.drag(.playhead, to: playback.duration * Double(touch.location.x / max(1, area.width)))
            } ended: {
                isDragging = false
                playback.endDrag(.playhead)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(row.name)的曲線")
        .accessibilityValue("第 \(TimeFormat.exact(playback.position))")
        .accessibilityAdjustableAction { direction in playback.step(by: direction == .increment ? 1 : -1) }
    }

    private func x(_ time: Double, _ area: CGRect) -> CGFloat {
        playback.duration > 0 ? area.width * (time / playback.duration).clamped(to: 0...1) : 0
    }

    private func y(_ value: Double, _ scale: ReadingScale, _ area: CGRect) -> CGFloat {
        area.height * (1 - scale.height(of: value))
    }

    /// Marks the smallest and the largest value.
    private func dot(at point: ReadingSeries.Point, _ color: Color, _ scale: ReadingScale, _ area: CGRect) -> some View {
        let place = ReadingCurve.place(of: point, scale: scale, duration: playback.duration, in: area)
        return Circle().fill(.black).overlay(Circle().strokeBorder(color, lineWidth: 2))
            .frame(width: 9, height: 9)
            .offset(x: place.x - 4.5, y: place.y - 4.5)
    }
}
