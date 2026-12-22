import Charts
import SwiftUI

// MARK: - Shared chart content (used both inline in landscape and in sheet for portrait)

struct AngleChartContent: View {
    let angleName: String
    let analyses: [FrameAnalysis]
    let currentTime: Double
    var onSeek: ((Double) -> Void)? = nil

    @State private var isDragging = false
    @State private var dragTime: Double? = nil

    var body: some View {
        let series = AngleSeries(angleName: angleName, analyses: analyses)
        VStack(spacing: 12) {
            // Stats row
            if let s = series.stats {
                HStack(spacing: 0) {
                    Button {
                        if let t = series.timeOfMinimum { onSeek?(t) }
                    } label: {
                        statCell(label: "最小", value: "\(Int(s.min))°", color: .red, tappable: true)
                    }.buttonStyle(.plain)
                    Divider().frame(height: 32).background(Color.white.opacity(0.15))
                    statCell(label: "平均", value: "\(Int(s.avg))°", color: .white)
                    Divider().frame(height: 32).background(Color.white.opacity(0.15))
                    Button {
                        if let t = series.timeOfMaximum { onSeek?(t) }
                    } label: {
                        statCell(label: "最大", value: "\(Int(s.max))°", color: .blue, tappable: true)
                    }.buttonStyle(.plain)
                }
            }

            // Chart
            Chart {
                ForEach(series.points) { pt in
                    LineMark(
                        x: .value("時間", pt.time),
                        y: .value("角度", pt.degrees),
                        series: .value("s", pt.segment)
                    )
                    .foregroundStyle(Color.purple)
                    .lineStyle(StrokeStyle(lineWidth: 2))

                    AreaMark(
                        x: .value("時間", pt.time),
                        y: .value("角度", pt.degrees)
                    )
                    .foregroundStyle(
                        LinearGradient(colors: [.purple.opacity(0.25), .clear],
                                       startPoint: .top, endPoint: .bottom)
                    )
                }
                let markerTime = dragTime ?? currentTime
                RuleMark(x: .value("現在", markerTime))
                    .foregroundStyle(isDragging ? Color.yellow.opacity(0.9) : Color.white.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: isDragging ? 2 : 1.5, dash: [4, 3]))
                    .annotation(position: .top, alignment: .center) {
                        if let cur = series.nearest(to: markerTime) {
                            Text("\(Int(cur.degrees))°")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundColor(isDragging ? .yellow : .white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    isDragging = true
                                    let plotOriginX = geo[proxy.plotAreaFrame].origin.x
                                    let x = value.location.x - plotOriginX
                                    if let t: Double = proxy.value(atX: x) {
                                        let clamped = max(0, min(t, series.lastTime ?? t))
                                        dragTime = clamped
                                        onSeek?(clamped)
                                    }
                                }
                                .onEnded { _ in
                                    isDragging = false
                                    dragTime = nil
                                }
                        )
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { val in
                    AxisValueLabel {
                        if let t = val.as(Double.self) {
                            Text(String(format: "%.1fs", t)).font(.caption2).foregroundColor(.white.opacity(0.5))
                        }
                    }
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.white.opacity(0.1))
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { val in
                    AxisValueLabel {
                        if let d = val.as(Double.self) {
                            Text("\(Int(d))°").font(.caption2).foregroundColor(.white.opacity(0.5))
                        }
                    }
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.white.opacity(0.1))
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    func statCell(label: String, value: String, color: Color, tappable: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption2).foregroundColor(.white.opacity(0.45))
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(color)
                .underline(tappable, color: color.opacity(0.4))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Angle chart sheet (portrait)

struct AngleChartSheet: View {
    let angleName: String
    let analyses: [FrameAnalysis]
    let currentTime: Double
    var onSeek: ((Double) -> Void)? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                Color(white: 0.08).ignoresSafeArea()
                AngleChartContent(
                    angleName: angleName,
                    analyses: analyses,
                    currentTime: currentTime,
                    onSeek: onSeek
                )
                .padding(16)
            }
            .navigationTitle(angleName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
}

// MARK: - Landscape chart panel wrapper (swipe-down to dismiss, like a sheet)

struct LandscapeChartPanel<Content: View>: View {
    let name: String
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var dragOffset: CGFloat = 0

    private let bg = Theme.posePanelGradient

    private let topInset: CGFloat = 44  // gap showing grid behind

    var body: some View {
        GeometryReader { geo in
            let visibleH = geo.size.height - topInset
            ZStack(alignment: .top) {
                // Background extends below visible area so no gap appears during drag
                bg
                    .frame(width: geo.size.width, height: visibleH + 300)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 0,
                                                      bottomTrailingRadius: 0, topTrailingRadius: 16))

                // Content constrained to visible height
                VStack(spacing: 0) {
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.white.opacity(0.3))
                            .frame(width: 36, height: 4)
                        Text(name)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)

                    content()
                }
                .frame(width: geo.size.width, height: visibleH)
            }
            .offset(y: topInset + max(0, dragOffset))
            .gesture(
                DragGesture()
                    .onChanged { v in dragOffset = v.translation.height }
                    .onEnded { v in
                        if v.translation.height > 60 {
                            onDismiss()
                        } else {
                            withAnimation(.spring(response: 0.3)) { dragOffset = 0 }
                        }
                    }
            )
        }
    }
}
