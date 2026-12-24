import SwiftUI

// Buttons for the screens with video on them. All of them are at least 44 pt in both
// directions, and look the same on the capture screen, in the player and in the analysis.

/// Round button with just an icon.
struct RoundIconButton: View {
    let icon: String
    /// What it does, for VoiceOver.
    let label: String
    var isOn = false
    var size: CGFloat = Theme.touchSize
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(isOn ? Theme.onAccent : Theme.videoInk)
                .frame(width: size, height: size)
                .background(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressedStyle())
        .environment(\.colorScheme, .dark)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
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

            SpeedPicker(speed: $playback.speed)
                .frame(maxWidth: .infinity, alignment: .trailing)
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
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: Theme.touchSize, height: Theme.touchSize)
                    .background(Theme.videoFill, in: Circle())
                    .contentShape(Circle())
            }
            .accessibilityLabel(playback.isPlaying ? "暫停" : "播放")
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
struct SpeedPicker: View {
    @Binding var speed: PlaybackSpeed

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PlaybackSpeed.allCases) { choice in
                let isChosen = choice == speed
                Button { speed = choice } label: {
                    Text(choice.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isChosen ? Theme.navy : Theme.videoInkSoft)
                        .frame(width: 36, height: 32)
                        .background(isChosen ? Color.white : .clear, in: Capsule())
                        .frame(height: Theme.touchSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressedStyle())
                .accessibilityLabel(choice.spokenTitle)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .background(Theme.videoFill, in: Capsule().inset(by: 3))
        .animation(.easeOut(duration: 0.15), value: speed)
    }
}

// MARK: - Playback clock

extension View {
    /// Calls `action` before every screen refresh, with the seconds since the one before.
    func onScreenRefresh(perform action: @escaping @MainActor (Double) -> Void) -> some View {
        modifier(ScreenRefreshModifier(action: action))
    }
}

private struct ScreenRefreshModifier: ViewModifier {
    let action: @MainActor (Double) -> Void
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
    private var action: @MainActor (Double) -> Void = { _ in }

    func start(_ action: @escaping @MainActor (Double) -> Void) {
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
