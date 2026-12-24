import SwiftUI

/// The angles at the moment on screen: a table of all joints — or, after tapping a row,
/// one joint with its curves. Fills the height it is given.
struct AnglePanel: View {
    @ObservedObject var playback: ClipPlayer
    @ObservedObject var analysis: PoseAnalysis
    /// The joint shown large; nil: the table.
    @Binding var opened: JointPair?

    /// The height with table rows of a certain height.
    static func height(rows: CGFloat) -> CGFloat { AngleTable.headerHeight + 4 * rows }

    var body: some View {
        ZStack {
            if analysis.isFinished, !analysis.foundSomebody {
                NobodyFound()
            } else if let opened {
                JointDetail(playback: playback, analysis: analysis, pair: opened) { show(nil) }
                    .transition(.opacity)
            } else {
                AngleTable(playback: playback, analysis: analysis) { show($0) }
                    .transition(.opacity)
            }
        }
    }

    private func show(_ pair: JointPair?) {
        withAnimation(.easeOut(duration: 0.18)) { opened = pair }
    }
}

private struct NobodyFound: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "figure.stand").font(.system(size: 34)).foregroundStyle(Theme.videoInkSoft)
            Text("沒有辨識到人").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.videoInk)
            Text("請選一支光線足夠、全身都在畫面裡的影片。")
                .font(.system(size: 14)).foregroundStyle(Theme.videoInkSoft)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - All joints

private struct AngleTable: View {
    @ObservedObject var playback: ClipPlayer
    @ObservedObject var analysis: PoseAnalysis
    let open: (JointPair) -> Void

    static let headerHeight: CGFloat = 20
    private static let nameWidth: CGFloat = 44
    private static let arrowWidth: CGFloat = 12

    var body: some View {
        let moment = analysis.isFinished ? playback.position : analysis.frames.last?.time ?? 0
        let frame = analysis.frame(at: moment)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Color.clear.frame(width: Self.nameWidth)
                SideName(side: .left).frame(maxWidth: .infinity, alignment: .leading)
                SideName(side: .right).frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: Self.arrowWidth)
            }
            .frame(height: Self.headerHeight)

            ForEach(JointPair.allCases) { pair in
                let left = frame?.angle(pair.left), right = frame?.angle(pair.right)
                Button { open(pair) } label: {
                    HStack(spacing: 10) {
                        Text(pair.name)
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.videoInk)
                            .frame(width: Self.nameWidth, alignment: .leading)
                        cell(left, pair.left, pair, Theme.leftSide, moment)
                        cell(right, pair.right, pair, Theme.rightSide, moment)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.videoInkSoft)
                            .frame(width: Self.arrowWidth)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressedStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(pair.name)，左 \(Self.spoken(left))，右 \(Self.spoken(right))")
                .accessibilityHint("點兩下看角度曲線")
                .accessibilityAddTraits(.isButton)
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.12)).frame(height: 1) }
                .padding(.top, 1)
            }
        }
    }

    private func cell(_ angle: JointAngle?, _ kind: JointAngleKind, _ pair: JointPair, _ color: Color, _ moment: Double) -> some View {
        HStack(spacing: 8) {
            AngleFigure(angle: angle, color: color, size: 23).frame(width: 46, alignment: .leading)
            AngleCurve(series: analysis.curves[kind], scale: analysis.curves.scale(for: pair), duration: playback.duration)
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .overlay {
                    GeometryReader { geo in
                        Rectangle().fill(.white)
                            .frame(width: 1.5)
                            .offset(x: (playback.duration > 0 ? moment / playback.duration : 0) * geo.size.width - 0.75)
                    }
                }
                .padding(.vertical, 9)
        }
        .frame(maxWidth: .infinity)
    }

    private static func spoken(_ angle: JointAngle?) -> String {
        guard let angle, angle.isValid else { return "未辨識到" }
        return "\(Int(angle.degrees.rounded())) 度"
    }
}

/// "● 左"
private struct SideName: View {
    let side: BodySide

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(side.color).frame(width: 7, height: 7)
            Text(side == .left ? "左" : "右").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.videoInkSoft)
        }
    }
}

/// An angle as a figure, or a dash where the joint was not recognised.
private struct AngleFigure: View {
    let angle: JointAngle?
    let color: Color
    let size: CGFloat

    var body: some View {
        let isKnown = angle?.isValid == true
        Text(isKnown ? AngleText.degrees(angle?.degrees ?? 0) : AngleText.unknown)
            .font(.timeFigures(size))
            .foregroundStyle(isKnown ? color : Theme.videoInkSoft)
            .lineLimit(1)
    }
}

// MARK: - One joint

/// Curves, and the smallest, average and largest angle within the chosen stretch.
/// Tapping the smallest or largest goes to the moment it happened.
private struct JointDetail: View {
    @ObservedObject var playback: ClipPlayer
    @ObservedObject var analysis: PoseAnalysis
    let pair: JointPair
    let close: () -> Void

    var body: some View {
        let frame = analysis.frame(at: playback.position)
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button(action: close) {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold))
                        Text(pair.name).font(.system(size: 17, weight: .semibold))
                    }
                    .foregroundStyle(Theme.videoInk)
                    .frame(height: Theme.touchSize)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressedStyle())
                .accessibilityLabel("\(pair.name)，回到全部角度")
                Spacer(minLength: 0)
                ForEach([(BodySide.left, pair.left), (.right, pair.right)], id: \.1) { side, kind in
                    HStack(spacing: 6) {
                        SideName(side: side)
                        AngleFigure(angle: frame?.angle(kind), color: side.color, size: 23).frame(width: 46, alignment: .leading)
                    }
                    .fixedSize()
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(height: 36)

            AngleChart(playback: playback, analysis: analysis, pair: pair)

            HStack(spacing: 12) {
                extent(of: pair.left, .left)
                extent(of: pair.right, .right)
            }
            .frame(height: Theme.touchSize)
        }
    }

    private func extent(of kind: JointAngleKind, _ side: BodySide) -> some View {
        let extent = analysis.isFinished ? analysis.curves[kind].extent(in: playback.range) : nil
        return HStack(spacing: 4) {
            figure("最小", extent?.smallest.degrees, side, goTo: extent?.smallest.time)
            figure("平均", extent?.average, side, goTo: nil)
            figure("最大", extent?.largest.degrees, side, goTo: extent?.largest.time)
        }
    }

    private func figure(_ name: String, _ degrees: Double?, _ side: BodySide, goTo time: Double?) -> some View {
        Button { if let time { playback.jump(to: time) } } label: {
            VStack(spacing: 1) {
                Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.videoInkSoft)
                Text(degrees.map(AngleText.degrees) ?? AngleText.unknown).font(.timeFigures(17)).foregroundStyle(side.color)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(time == nil ? .clear : Theme.videoFill, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressedStyle())
        .allowsHitTesting(time != nil)
        .accessibilityLabel("\(side == .left ? "左" : "右")側\(name)")
        .accessibilityValue(degrees.map { "\(Int($0.rounded())) 度" } ?? "未辨識到")
        .accessibilityHint(time == nil ? "" : "點兩下跳到那個瞬間")
    }
}
