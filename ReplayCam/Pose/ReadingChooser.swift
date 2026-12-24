import SwiftUI

/// Choosing which angles and speeds are shown below a video: the joints are tapped on a drawn
/// body. Used on the analysis page, for the video there, and in the settings, for all others.
struct ReadingChooser<Footer: View>: View {
    @Binding var choice: ReadingChoice
    /// Goes below the words.
    @ViewBuilder let footer: Footer

    @State private var measure = Measure.angle
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > geo.size.height {
                HStack(spacing: 20) {
                    figure
                    VStack(spacing: 14) {
                        measurePicker
                        ScrollView { words }.scrollBounceBehavior(.basedOnSize)
                        footer
                    }
                    .frame(maxWidth: 360)
                }
            } else {
                // Scrolls only where very large text leaves too little room for the body.
                ViewThatFits(in: .vertical) {
                    upright
                    ScrollView { upright }
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        .sensoryFeedback(.selection, trigger: choice)
    }

    private var upright: some View {
        VStack(spacing: 14) {
            measurePicker
            figure.frame(minHeight: 260, maxHeight: textSize.isAccessibilitySize ? 260 : 520)
            words
            footer
        }
    }

    private var figure: some View {
        BodyWithJoints(measure: measure, choice: $choice)
            .background(Theme.navy, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }

    private var measurePicker: some View {
        Picker("要選的是", selection: $measure) {
            ForEach(Measure.allCases) { Text("\($0.name)（\(choice.count(of: $0))）").tag($0) }
        }
        .pickerStyle(.segmented)
    }

    /// All or nothing, what has been chosen so far, and what the measure is. Always equally
    /// high, whatever is chosen: otherwise the joints would move away under the finger. (With
    /// very large text it is the body that always has the same height.)
    private var words: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    whatToDo
                    Spacer(minLength: 0)
                    allOrNothing.padding(.trailing, -10)
                }
                // Only with very large text.
                VStack(alignment: .leading, spacing: 0) {
                    whatToDo
                    allOrNothing.padding(.leading, -10)
                }
            }
            Text(choice.groups.isEmpty ? "影片下方不會顯示任何數字。" : "影片下方會顯示：\(choice.summary)。")
                .font(.subheadline).foregroundStyle(Theme.ink)
                .lineLimit(textSize.isAccessibilitySize ? 20 : 2, reservesSpace: !textSize.isAccessibilitySize)
                .minimumScaleFactor(0.7)
            ZStack(alignment: .topLeading) {
                ForEach(Measure.allCases) {
                    Text(explanation(of: $0)).opacity($0 == measure ? 1 : 0).accessibilityHidden($0 != measure)
                }
            }
            .font(.footnote).foregroundStyle(Theme.inkSoft)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var whatToDo: some View {
        Text("點部位來選").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
    }

    private var allOrNothing: some View {
        func label(_ title: String) -> some View {
            Text(title).font(.subheadline).padding(.horizontal, 10).frame(minHeight: Theme.touchSize).contentShape(Rectangle())
        }
        return HStack(spacing: 0) {
            Button { choice.choose(all: true, of: measure) } label: { label("全選") }
                .disabled(choice.count(of: measure) == measure.pairs.count * 2)
            Button { choice.choose(all: false, of: measure) } label: { label("全部取消") }
                .disabled(choice.count(of: measure) == 0)
        }
        .buttonStyle(.borderless)
        .tint(Theme.tint)
    }

    private func explanation(of measure: Measure) -> String {
        switch measure {
        case .angle: "圖上塗色的就是要量的夾角。手肘和膝蓋完全伸直時是 180°。"
        case .speed: "部位在畫面上移動得多快（m/s，每秒幾公尺），由身體在畫面上的大小估算。拍攝時鏡頭要固定不動。適合比較左右或找最快的瞬間；非常快的動作，數字會偏低。"
        }
    }
}

// MARK: - The body

/// The drawn body, on which every joint that has something to choose can be tapped.
private struct BodyWithJoints: View {
    let measure: Measure
    @Binding var choice: ReadingChoice

    var body: some View {
        GeometryReader { geo in
            let layout = BodyLayout(in: geo.size)
            ZStack {
                Canvas { ctx, _ in draw(layout, in: ctx) }
                    .accessibilityHidden(true)
                ForEach([CocoKeypoint.leftShoulder, .rightShoulder], id: \.self) { shoulder in
                    Text(shoulder.side == .left ? "左" : "右")
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(shoulder.side.color)
                        .position(x: layout.nameMiddle(of: shoulder).x, y: layout.top + 0.075 * layout.height)
                        .accessibilityHidden(true)
                }
                ForEach(measure.pairs) { pair in
                    ForEach([pair.left, pair.right], id: \.self) { joint in
                        let reading = Reading(measure: measure, joint: joint)
                        JointMark(name: pair.name, reading: reading, isChosen: choice.contains(reading)) { choice.toggle(reading) }
                            .position(layout.markMiddle(of: joint))
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { touch in
                if let joint = layout.joint(at: touch, among: measure.pairs) { choice.toggle(Reading(measure: measure, joint: joint)) }
            }
        }
    }

    private func draw(_ layout: BodyLayout, in ctx: GraphicsContext) {
        ctx.fill(BodyFigure.outline(height: layout.height, x: layout.middle, top: layout.top), with: .color(.white.opacity(0.13)))
        // The angles that are chosen, between the bones they are measured between.
        if measure == .angle {
            for kind in JointAngleKind.allCases where choice.contains(Reading(measure: .angle, joint: kind.joints.1)) {
                let wedge = Path(angleAt: layout.point(kind.joints.1), between: layout.point(kind.joints.0),
                                 and: layout.point(kind.joints.2), radius: 0.1 * layout.height)
                ctx.fill(wedge, with: .color(kind.joints.1.side.color.opacity(0.5)))
            }
        }
        for (side, line) in BodyFigure.bones(height: layout.height, x: layout.middle, top: layout.top) {
            ctx.stroke(line, with: .color(side == .center ? .white.opacity(0.4) : side.color.opacity(0.75)),
                       style: StrokeStyle(lineWidth: max(3, layout.height * 0.009), lineCap: .round, lineJoin: .round))
        }
    }
}

/// A joint on the drawn body: a ring, filled and ticked once it is chosen, with its name beside
/// it. Touches go to the whole body, which knows the joint nearest to the finger.
private struct JointMark: View {
    let name: String
    let reading: Reading
    let isChosen: Bool
    /// For VoiceOver.
    let toggle: () -> Void

    var body: some View {
        let side = reading.joint.side
        HStack(spacing: BodyLayout.gap) {
            if side == .right { ring }
            Text(name)
                .font(.system(size: 13, weight: isChosen ? .semibold : .regular))
                .foregroundStyle(.white.opacity(isChosen ? 1 : 0.7))
                .fixedSize()
                .frame(width: BodyLayout.nameWidth)
            if side == .left { ring }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(side == .left ? "左" : "右")\(name)\(reading.measure.name)")
        .accessibilityValue(isChosen ? "會顯示" : "不顯示")
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, toggle)
    }

    private var ring: some View {
        ZStack {
            Circle().fill(isChosen ? reading.joint.side.color : Theme.navy)
            Circle().strokeBorder(isChosen ? .white : reading.joint.side.color, lineWidth: 2.5)
            if isChosen {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.navy)
            }
        }
        .frame(width: BodyLayout.ring, height: BodyLayout.ring)
    }
}

// MARK: - Where it is used

/// The choice for the video being looked at. It can be made the usual one from here.
struct ReadingChooserSheet: View {
    @Binding var choice: ReadingChoice
    /// What the settings say.
    @Binding var usual: ReadingChoice

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ReadingChooser(choice: $choice) {
                Button { usual = choice } label: {
                    Label(choice == usual ? "這就是預設的內容" : "設為預設，以後都這樣顯示",
                          systemImage: choice == usual ? "checkmark" : "pin")
                        .frame(maxWidth: 360, minHeight: 30)
                }
                .buttonStyle(.bordered)
                .tint(Theme.tint)
                .disabled(choice == usual)
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.vertical, 12)
            .background(Theme.page.ignoresSafeArea())
            .navigationTitle("要看的角度和速度")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .tint(Theme.tint)
    }
}

/// The usual choice, in the settings.
struct UsualReadingsPage: View {
    @Binding var usual: ReadingChoice

    var body: some View {
        ReadingChooser(choice: $usual) { EmptyView() }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.vertical, 12)
            .background(Theme.page.ignoresSafeArea())
            .navigationTitle("分析後顯示的內容")
            .pageNavigationBar()
    }
}
