import SwiftUI

// Buttons for the screens with video on them. All of them are at least 44 pt in both
// directions, and look the same on the capture screen, in the player and in the analysis.

/// Round button with just an icon.
struct RoundIconButton: View {
    let icon: String
    /// What it does, for VoiceOver.
    let label: String
    var isOn = false
    var color: Color = Theme.videoInk
    let action: () -> Void

    var body: some View {
        Button(action: action) { RoundIcon(icon: icon, isOn: isOn, color: color) }
            .buttonStyle(PressedStyle())
            .accessibilityLabel(label)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// How a round button looks; on its own, the label of a menu.
struct RoundIcon: View {
    let icon: String
    var isOn = false
    var color: Color = Theme.videoInk

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(isOn ? Theme.onAccent : color)
            .frame(width: Theme.touchSize, height: Theme.touchSize)
            .background(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
            .contentShape(Circle())
            .environment(\.colorScheme, .dark)
    }
}

/// Wide button with a text. `.main` for the one thing the screen is for, `.quiet` for the rest.
struct WideButtonStyle: ButtonStyle {
    enum Kind { case main, quiet }
    var kind: Kind = .main
    var height: CGFloat = 52
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(kind == .main ? Theme.onAccent : Theme.videoInk)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background(kind == .main ? Theme.accent : Theme.videoFill,
                        in: RoundedRectangle(cornerRadius: Theme.buttonRadius))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: Theme.buttonRadius))
    }
}

/// Icon and text of a wide button, one above the other where the button is narrow.
struct WideButtonLabel: View {
    let title: String
    let icon: String
    let isStacked: Bool

    var body: some View {
        let layout = isStacked ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Image(systemName: icon).frame(height: 21)
            Text(title).font(.system(size: isStacked ? 14 : 17, weight: .semibold))
        }
    }
}

/// Icon and text of a save button in each of its states.
struct SaveLabel: View {
    let state: SaveButtonState
    let action: String
    let isStacked: Bool
    /// How much will be saved, below the text; only where it is not written elsewhere.
    var length: String?

    var body: some View {
        let layout = isStacked ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            switch state {
            case .saving: ProgressView().controlSize(.small).tint(.primary).frame(height: 21)
            case .saved:  Image(systemName: "checkmark").frame(height: 21)
            default:      Image(systemName: "square.and.arrow.down").frame(height: 21)
            }
            Text(state.title(action: action))
                .font(.system(size: isStacked ? 14 : 17, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let length { Text(length).font(.timeFigures(16)) }
        }
        // Otherwise the old and the new text lie over each other for a moment.
        .animation(nil, value: state)
    }
}

/// Dims whatever it is while a finger is on it.
struct PressedStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The app's sign for "replay", as on its icon: an arrow going back round a play triangle.
struct ReplayGlyph: View {
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: size, weight: .bold))
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.32, weight: .bold))
                .offset(x: size * 0.03, y: size * 0.07)
        }
        .accessibilityHidden(true)
    }
}

/// Play, frame by frame, and speed — for anything that can be played as a range.
struct PlaybackControls<Playback: RangePlayback>: View {
    @ObservedObject var playback: Playback
    /// False where the speeds are somewhere else on the screen.
    var showsSpeed = true
    /// The moment on screen, as text.
    let timeText: (Double) -> String

    var body: some View {
        HStack(spacing: 0) {
            Text(timeText(playback.position))
                .font(.timeFigures(20))
                .foregroundStyle(Theme.videoInk)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            FrameStepButtons(playback: playback)

            if showsSpeed {
                SpeedPicker(playback: playback)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(height: Theme.touchSize)
    }
}

/// One picture back, play/pause, one picture forward.
struct FrameStepButtons<Playback: RangePlayback>: View {
    @ObservedObject var playback: Playback
    var isVertical = false

    var body: some View {
        let layout = isVertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        layout {
            stepButton("backward.frame.fill", label: "往前一格", by: -1)
            Button { playback.togglePlayback() } label: {
                Group {
                    if playback.isWaiting {
                        ProgressView().tint(Theme.videoInk)
                    } else {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: Theme.touchSize, height: Theme.touchSize)
                .background(Theme.videoFill, in: Circle())
                .contentShape(Circle())
            }
            .accessibilityLabel(playback.isPlaying ? "暫停" : "播放")
            .accessibilityValue(playback.isWaiting ? "等待中" : "")
            stepButton("forward.frame.fill", label: "往後一格", by: 1)
        }
        .buttonStyle(PressedStyle())
        .foregroundStyle(Theme.videoInk)
    }

    private func stepButton(_ icon: String, label: String, by count: Int) -> some View {
        Button { playback.step(by: count) } label: {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: Theme.touchSize, height: Theme.touchSize)
                .contentShape(Rectangle())
        }
        // Keeps stepping while the finger stays down.
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

/// ¼× ½× 1×
struct SpeedPicker<Playback: RangePlayback>: View {
    @ObservedObject var playback: Playback
    /// One above the other, for the wide layouts.
    var isVertical = false

    var body: some View {
        let layout = isVertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(PlaybackSpeed.allCases) { choice in
                let isChosen = choice == playback.speed
                Button { playback.speed = choice } label: {
                    Text(choice.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isChosen ? Theme.navy : Theme.videoInkSoft)
                        .frame(width: isVertical ? 44 : 36, height: isVertical ? 34 : 32)
                        .background(isChosen ? Color.white : .clear, in: Capsule())
                        .frame(width: isVertical ? 52 : nil, height: Theme.touchSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressedStyle())
                .accessibilityLabel(choice.spokenTitle)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(.horizontal, isVertical ? 0 : 3)
        .background(Theme.videoFill, in: RoundedRectangle(cornerRadius: 24).inset(by: isVertical ? 0 : 3))
        .animation(.easeOut(duration: 0.15), value: playback.speed)
    }
}

// MARK: - Dragging

extension View {
    /// A drag with one finger that always comes to an end: `ended` is called exactly once
    /// for every drag `moved` was called for.
    ///
    /// SwiftUI's own `onEnded` is not called when iOS takes the touch away — a call comes
    /// in, the app is left — and whatever was waiting for the finger to be lifted would wait
    /// forever.
    func onDrag(minimumDistance: CGFloat = 0, in space: CoordinateSpace = .local, including mask: GestureMask = .all,
                moved: @escaping (DragGesture.Value) -> Void, ended: @escaping () -> Void) -> some View {
        modifier(DragModifier(minimumDistance: minimumDistance, space: space, mask: mask, moved: moved, ended: ended))
    }
}

private struct DragModifier: ViewModifier {
    let minimumDistance: CGFloat
    let space: CoordinateSpace
    let mask: GestureMask
    let moved: (DragGesture.Value) -> Void
    let ended: () -> Void

    /// Goes back to false by itself, also when the touch is taken away.
    @GestureState private var isDown = false
    @State private var isMoving = false

    func body(content: Content) -> some View {
        content
            .gesture(
                DragGesture(minimumDistance: minimumDistance, coordinateSpace: space)
                    .updating($isDown) { _, isDown, _ in isDown = true }
                    .onChanged { touch in
                        if !isMoving { isMoving = true }
                        moved(touch)
                    }
                    .onEnded { _ in finish() },
                including: mask
            )
            .onChange(of: isDown) { _, isDown in if !isDown { finish() } }
    }

    private func finish() {
        guard isMoving else { return }
        isMoving = false
        ended()
    }
}

// MARK: - Playback clock

extension View {
    /// Calls `action` before every screen refresh, with the seconds since the one before.
    func onScreenRefresh(perform action: @escaping (Double) -> Void) -> some View {
        modifier(ScreenRefreshModifier(action: action))
    }
}

private struct ScreenRefreshModifier: ViewModifier {
    let action: (Double) -> Void
    @State private var clock = ScreenClock()

    func body(content: Content) -> some View {
        content
            .onAppear { clock.start(action) }
            .onDisappear { clock.stop() }
    }
}

/// A display link with a closure. It holds on to itself while running, so it has to be stopped.
@MainActor
private final class ScreenClock: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var action: (Double) -> Void = { _ in }

    func start(_ action: @escaping (Double) -> Void) {
        stop()
        self.action = action
        last = 0
        let link = CADisplayLink(target: self, selector: #selector(refresh))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        action = { _ in }
    }

    @objc private func refresh(_ link: CADisplayLink) {
        if last > 0 { action(link.timestamp - last) }
        last = link.timestamp
    }
}
