import SwiftUI

/// The bar at the bottom of the capture screen: switch camera, mirror, the delay
/// and clip-length sliders, and the save button.
struct CaptureControlPanel: View {
    @Binding var delay: Double
    @Binding var saveDuration: Double
    @Binding var isMirrored: Bool
    let delayRange: ClosedRange<Double>
    let saveRange: ClosedRange<Double>
    let saveState: SaveButtonState
    let safeAreaInsets: EdgeInsets
    let onSwitchCamera: () -> Void
    let onSave: () -> Void

    var body: some View {
        let isLandscape = UIScreen.main.bounds.width > UIScreen.main.bounds.height
        let bottomPad   = max(safeAreaInsets.bottom, 12)
        let sidePad     = max(safeAreaInsets.leading, 20)

        HStack(alignment: .center, spacing: 14) {
            // Camera switch + mirror buttons
            if isLandscape {
                HStack(spacing: 8) { cameraButton; mirrorButton }
            } else {
                VStack(spacing: 8) { cameraButton; mirrorButton }
            }

            // Sliders
            VStack(spacing: isLandscape ? 8 : 12) {
                delaySlider
                saveDurationSlider
            }

            saveButton
        }
        .padding(.horizontal, sidePad)
        .padding(.top, isLandscape ? 10 : 14)
        .padding(.bottom, isLandscape ? max(bottomPad, 8) : bottomPad + 8)
        .background(
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: - Round buttons

    private var cameraButton: some View {
        Button(action: onSwitchCamera) {
            Image(systemName: "arrow.triangle.2.circlepath.camera")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
    }

    private var mirrorButton: some View {
        Button { isMirrored.toggle() } label: {
            Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(isMirrored ? .yellow : .white)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sliders

    /// Single-line layout: [icon label]  [━━●━━━━━]  [value]
    private func sliderRow(
        icon: String,
        label: String,
        valueText: String,
        slider: some View
    ) -> some View {
        HStack(spacing: 10) {
            Label(label, systemImage: icon)
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.7))
                .fixedSize()

            slider

            Text(valueText)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .monospacedDigit()
                .frame(width: 34, alignment: .trailing)
        }
    }

    private var delaySlider: some View {
        sliderRow(
            icon: "clock",
            label: "延遲",
            valueText: "\(Int(delay))s",
            slider: Slider(value: $delay, in: delayRange, step: 1)
                .tint(.white)
        )
    }

    private var saveDurationSlider: some View {
        sliderRow(
            icon: "clock.arrow.circlepath",
            label: "儲存長度",
            valueText: "\(Int(saveDuration))s",
            slider: Slider(value: $saveDuration, in: saveRange, step: 1)
                .tint(.white)
        )
    }

    // MARK: - Save button (compact vertical, sits beside the sliders)

    private var saveButton: some View {
        Button(action: onSave) {
            VStack(spacing: 7) {
                if saveState == .saving {
                    ProgressView().scaleEffect(0.85).tint(.white)
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 24))
                }
                Text(saveState.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundColor(.white)
            .frame(width: 62)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(saveState.color)
            )
        }
        .disabled(!saveState.isEnabled)
        .buttonStyle(.plain)
    }
}

private extension SaveButtonState {
    var color: Color {
        switch self {
        case .saving:    return .orange
        case .ready:     return .blue
        case .preparing: return .gray.opacity(0.4)
        }
    }
}
