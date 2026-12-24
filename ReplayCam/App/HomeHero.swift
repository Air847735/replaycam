import SwiftUI

/// The top of the home page: what the app does, as a picture, and the button that starts it.
struct HomeHero: View {
    /// The delay the capture screen will open with, in seconds.
    let delay: Int
    /// False stops the runners (page not visible, or the user prefers no motion).
    let isMoving: Bool
    /// Height of the picture. Nil: whatever height is left (wide layout).
    let pictureHeight: CGFloat?
    /// Leaves out the second line of text, where height is scarce.
    var isCompact = false
    let onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RunnerSequence(delay: delay, isMoving: isMoving)
                .frame(minHeight: 60, idealHeight: pictureHeight, maxHeight: pictureHeight ?? 400)

            VStack(alignment: .leading, spacing: 6) {
                Text("看見 \(Text("\(delay)").font(.timeFigures(42, weight: .heavy))) 秒前的自己")
                    .font(.system(size: 30, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !isCompact {
                    Text("延遲播放剛才的動作，隨時回放、存下片段。")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(.white)
            .padding(.top, isCompact ? 6 : 14)

            Button(action: onStart) {
                Label("開始拍攝", systemImage: "camera.fill")
            }
            .buttonStyle(WideButtonStyle(kind: .main, height: 56))
            .frame(maxWidth: 460)
            .padding(.top, isCompact ? 10 : 18)
        }
        .padding(.horizontal, Theme.pageMargin)
        .padding(.top, 8)
        .padding(.bottom, isCompact ? 10 : 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The hero's background: the TISS colours, with the pattern faintly on them.
struct HeroBackground: View {
    var body: some View {
        LinearGradient(colors: [Theme.navy, Theme.blue], startPoint: .top, endPoint: .bottom)
            .overlay {
                Image("tiss_pattern")
                    .resizable(resizingMode: .tile)
                    .opacity(0.09)
                    // Starts below the navigation bar, which has no pattern.
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .center))
            }
            .clipped()
    }
}

/// One runner at successive moments, the way athletes were first photographed in motion.
/// The rightmost is now; the one in the viewfinder is what the capture screen shows.
private struct RunnerSequence: View {
    let delay: Int
    let isMoving: Bool

    /// Seconds one stride takes here: slow motion.
    private static let strideSeconds = 3.2
    /// How far back in the stride the next runner to the left is.
    private static let phaseStep = 0.29
    /// Which runner is in the viewfinder, counted from the right.
    private static let framed = 2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isMoving)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate / Self.strideSeconds
            Canvas { context, size in
                draw(in: context, size: size, phase: phase.truncatingRemainder(dividingBy: 1))
            }
        }
        // The runners go on to the left edge of the screen.
        .padding(.horizontal, -Theme.pageMargin)
        .ignoresSafeArea(edges: .leading)
        .overlay { GeometryReader { geo in labels(Layout(right: geo.size.width, height: geo.size.height)) } }
        .accessibilityElement()
        .accessibilityLabel("跑者的連續動作，取景框裡是 \(delay) 秒前的瞬間")
    }

    /// Where things are, counted from the right-hand page margin.
    private struct Layout {
        let height: CGFloat, ground: CGFloat, spacing: CGFloat, nowX: CGFloat

        init(right: CGFloat, height available: CGFloat) {
            height = available * 0.71
            ground = available * 0.94
            spacing = height * 0.52
            nowX = right - height * 0.30
        }

        var frame: CGRect {
            CGRect(x: nowX - CGFloat(RunnerSequence.framed) * spacing - height * 0.46, y: ground - height * 1.17,
                   width: height * 0.94, height: height * 1.23)
        }
    }

    private func draw(in context: GraphicsContext, size: CGSize, phase: Double) {
        let layout = Layout(right: size.width - Theme.pageMargin, height: size.height)
        let count = Int(layout.nowX / layout.spacing) + 2

        func runner(_ index: Int) -> (Path, CGPoint) {
            let foot = CGPoint(x: layout.nowX - CGFloat(index) * layout.spacing, y: layout.ground)
            return (RunnerPose(phase: phase - Double(index) * Self.phaseStep).silhouette(height: layout.height, at: foot), foot)
        }

        // The time line they run on.
        var line = Path()
        line.move(to: CGPoint(x: 0, y: layout.ground + 3))
        line.addLine(to: CGPoint(x: size.width, y: layout.ground + 3))
        context.stroke(line, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.5)]),
                                                   startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), lineWidth: 1)

        // The older, the fainter; the one in the viewfinder last, on top.
        for index in stride(from: count, through: 0, by: -1) where index != Self.framed {
            let (shape, _) = runner(index)
            let color: Color = index == 0 ? Theme.sky : .white
            let opacity = index == 0 ? 0.85 : index < Self.framed ? 0.26 : max(0.05, 0.34 - 0.05 * Double(index))
            context.fill(shape, with: .color(color.opacity(opacity)))
        }
        let (shape, foot) = runner(Self.framed)
        context.fill(Path(ellipseIn: CGRect(x: foot.x - layout.height * 0.26, y: layout.ground, width: layout.height * 0.52, height: 6)),
                     with: .color(Theme.navy.opacity(0.5)))
        context.fill(shape, with: .color(.white))
    }

    private func labels(_ layout: Layout) -> some View {
        ZStack(alignment: .topLeading) {
            let frame = layout.frame
            ViewfinderCorners()
                .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
            // The same signs as on the capture screen.
            Text("\(delay) 秒前")
                .font(.system(size: 13, weight: .bold).monospacedDigit())
                .foregroundStyle(Theme.navy)
                .padding(.horizontal, 10).frame(height: 24)
                .background(.white, in: Capsule())
                .fixedSize()
                .frame(width: frame.width)
                .offset(x: frame.minX, y: frame.minY - 12)
            HStack(spacing: 4) {
                Circle().fill(Theme.live).frame(width: 7, height: 7)
                Text("現在").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
            }
            .padding(.horizontal, 9).frame(height: 24)
            .background(.black.opacity(0.35), in: Capsule())
            .fixedSize()
            .frame(width: 80)
            .offset(x: min(layout.nowX - 40 + layout.height * 0.04, layout.nowX + layout.height * 0.30 - 66), y: frame.minY - 12)
        }
    }
}

/// The four corners of a viewfinder.
private struct ViewfinderCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let arm = min(rect.width, rect.height) * 0.17, r: CGFloat = 8
        var path = Path()
        for (corner, dx, dy) in [(CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0), (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
                                 (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0), (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0)] {
            path.move(to: CGPoint(x: corner.x, y: corner.y + dy * arm))
            path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * r))
            path.addQuadCurve(to: CGPoint(x: corner.x + dx * r, y: corner.y), control: corner)
            path.addLine(to: CGPoint(x: corner.x + dx * arm, y: corner.y))
        }
        return path
    }
}
