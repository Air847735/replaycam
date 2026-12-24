import SwiftUI

// The controls of the capture screen, as pieces that the upright and the wide layout
// in `CaptureView` arrange differently.

// MARK: - The time strip

/// The strip under the picture: the running footage, or — in a replay — the same
/// footage with handles to choose a stretch of it. Touching the running strip opens
/// a replay at that point, and the same finger can go on looking for the right moment.
struct CaptureTimeline: View {
    @ObservedObject var camera: CameraManager
    @Binding var delay: Double
    let delayLimits: ClosedRange<Double>
    let saveSpan: ClosedRange<Double>
    let isMirrored: Bool
    /// Wide layout: the scale is written beside the strip instead of under it.
    let isWide: Bool

    /// The finger that opened the replay is still down.
    @State private var isOpening = false

    static let stripHeight: CGFloat = 52
    /// The strip reaches a little further out than the buttons, so that its pictures
    /// (not its handles) line up with them.
    static let stripMargin: CGFloat = 4

    var body: some View {
        VStack(spacing: 6) {
            if isWide {
                strip
                    .overlay(alignment: .top) {
                        if camera.replay == nil { delayMarker.offset(y: -Theme.touchSize - 6) }
                    }
                    .timeScale { edgeText(.start) } end: { edgeText(.end) }
            } else {
                if camera.replay == nil { delayMarker }
                strip
                Group {
                    if let replay = camera.replay {
                        RangeCaption(playback: replay) { ReplayText.ago(replay.duration - $0) }
                    } else {
                        HStack { edgeText(.start); Spacer(); edgeText(.end) }
                    }
                }
                .padding(.horizontal, 20)
                .frame(height: 18)
            }
        }
    }

    // MARK: Strip

    private var delayMarker: some View {
        // In the wide layout the tag lies over the picture, between the columns of buttons.
        DelayMarker(delay: $delay, limits: delayLimits, window: camera.bufferSeconds,
                    margins: isWide ? (12, 46) : (16, 16))
            .frame(height: Theme.touchSize)
            .padding(.horizontal, Self.stripMargin)
    }

    private var strip: some View {
        GeometryReader { geo in
            ZStack {
                if let replay = camera.replay {
                    RangeStrip(playback: replay, isMirrored: isMirrored) { time in
                        ReplayText.ago(replay.duration - time)
                    }
                    .transition(.identity)
                } else {
                    LiveStrip(film: camera.filmstrip, window: camera.bufferSeconds, isPaused: camera.isStalled,
                              isMirrored: isMirrored, delay: delay, saveSpan: saveSpan)
                        .transition(.identity)
                        .accessibilityElement()
                        .accessibilityLabel("最近 \(Int(camera.bufferSeconds)) 秒的畫面")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { camera.startReplay() }
                }
            }
            .contentShape(Rectangle())
            .gesture(openByTouch(width: geo.size.width),
                     including: camera.replay == nil || isOpening ? .gesture : .subviews)
        }
        .frame(height: Self.stripHeight)
        .padding(.horizontal, Self.stripMargin)
    }

    private func openByTouch(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { touch in
                if !isOpening {
                    camera.startReplay()
                    guard let replay = camera.replay else { return }
                    isOpening = true
                    replay.beginDrag(.playhead)
                }
                let layout = RangeStripLayout(width: width, duration: camera.bufferSeconds)
                camera.replay?.select(from: layout.time(atX: touch.location.x))
            }
            .onEnded { _ in
                if isOpening { camera.replay?.endDrag(.playhead) }
                isOpening = false
            }
    }

    // MARK: Scale

    /// What the left or right end of the strip stands for; in a replay, where the
    /// chosen stretch begins or ends.
    @ViewBuilder private func edgeText(_ edge: RangeStripPart) -> some View {
        if let replay = camera.replay {
            RangeEdgeText(playback: replay, edge: edge) { ReplayText.ago(replay.duration - $0) }
        } else {
            Text(edge == .start ? "\(Int(camera.bufferSeconds)) 秒前" : "現在").timeScaleStyle()
        }
    }
}

/// How moments of a replay are written.
enum ReplayText {
    /// "12.3 秒前"; the right end of the strip is "現在".
    static func ago(_ seconds: Double) -> String {
        seconds < 0.05 ? "現在" : String(format: "%.1f 秒前", seconds)
    }
}

// MARK: - Buttons

/// Opens the replay.
struct ReplayButton: View {
    let isEnabled: Bool
    let isWide: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            let layout = isWide ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                ReplayGlyph(size: 21)
                Text("回放")
            }
        }
        .buttonStyle(WideButtonStyle(kind: .main, height: isWide ? 72 : 52))
        .disabled(!isEnabled)
    }
}

/// Saves what was just seen on the big picture, with a menu for how much of it.
struct QuickSaveButton: View {
    let state: SaveButtonState
    /// What was chosen; at high frame rates the buffer may hold less.
    @Binding var seconds: Double
    /// Seconds the buffer can hold.
    let window: Double
    let isWide: Bool
    let action: () -> Void

    private var length: Double { min(seconds, window) }

    var body: some View {
        let layout = isWide ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 1))
        layout {
            Button(action: action) {
                SaveLabel(state: state, action: isWide ? "儲存" : "儲存剛才 \(Int(length)) 秒", isStacked: isWide)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .disabled(state == .preparing)
            .allowsHitTesting(state.isEnabled)
            .opacity(state == .preparing ? 0.4 : 1)
            .accessibilityLabel(state.title(action: "儲存剛才 \(Int(length)) 秒"))
            .background(Theme.videoFill)

            LengthMenu(seconds: $seconds, window: window, isWide: isWide)
                .equatable()
        }
        .font(.system(size: 17, weight: .semibold).monospacedDigit())
        .foregroundStyle(Theme.videoInk)
        .buttonStyle(PressedStyle())
        .frame(height: isWide ? 72 + 1 + Theme.touchSize : 52)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Theme.buttonRadius))
    }
}

/// How much the quick save takes. Only updated when something in it changes: a menu that
/// is rebuilt while it is open does not react to touches.
private struct LengthMenu: View, Equatable {
    @Binding var seconds: Double
    let window: Double
    let isWide: Bool

    static func == (a: LengthMenu, b: LengthMenu) -> Bool {
        a.seconds == b.seconds && a.window == b.window && a.isWide == b.isWide
    }

    var body: some View {
        let length = Int(min(seconds, window))
        Menu {
            Picker("儲存長度", selection: $seconds) {
                ForEach(CaptureScreenMath.quickSaveLengths(window: window), id: \.self) { choice in
                    Text(choice == window ? "全部（\(Int(choice)) 秒）" : "\(Int(choice)) 秒").tag(choice)
                }
            }
        } label: {
            HStack(spacing: 4) {
                if isWide { Text("\(length) 秒") }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .semibold))
            }
            .frame(maxWidth: isWide ? .infinity : 48, maxHeight: isWide ? Theme.touchSize : .infinity)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("儲存長度")
        .accessibilityValue("\(length) 秒")
        .background(Theme.videoFill)
    }
}

/// Saves the stretch chosen in the replay.
struct SaveRangeButton: View {
    let state: SaveButtonState
    @ObservedObject var player: ReplayPlayer
    let isWide: Bool
    let action: () -> Void

    var body: some View {
        let length = TimeFormat.exact(player.range.upperBound - player.range.lowerBound)
        Button(action: action) {
            // Upright, the length is written under the strip.
            SaveLabel(state: state, action: "儲存這一段", isStacked: isWide, length: isWide ? length : nil)
        }
        .buttonStyle(WideButtonStyle(kind: .main, height: isWide ? 92 : 52))
        .disabled(state == .preparing)
        .allowsHitTesting(state.isEnabled)   // "儲存中" is not dimmed, so it can be read
        .accessibilityValue(length)
    }
}
