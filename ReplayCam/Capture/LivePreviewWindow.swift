import SwiftUI

/// The small window showing the camera right now. Drag to move it, pinch to resize it.
struct LivePreviewWindow: View {
    /// Where the window is. Kept by the screen, so the window is where the user left it
    /// when it comes back after a replay.
    struct Place {
        /// Nil until the window is first dragged.
        var center: CGPoint?
        var scale: CGFloat = 1
    }

    @ObservedObject var live: CameraPicture
    let isMirrored: Bool
    /// Size of the area the window can be moved around in.
    let containerSize: CGSize
    @Binding var place: Place

    @GestureState private var dragged: CGSize = .zero
    @GestureState private var pinched: CGFloat = 1

    var body: some View {
        // Nothing to show while the camera is off or paused.
        if let image = live.image { window(image) }
    }

    private func window(_ image: UIImage) -> some View {
        let center = place.center ?? CaptureScreenMath.defaultPreviewPosition(in: containerSize)
        let scale = (place.scale * pinched).clamped(to: CaptureScreenMath.previewScaleRange)
        let base = CaptureScreenMath.previewBaseSize(imageSize: image.size)

        return picture(image, size: CGSize(width: base.width * scale, height: base.height * scale))
            .position(moved(center, by: dragged))
            .gesture(
                DragGesture()
                    .updating($dragged) { value, state, _ in state = value.translation }
                    .onEnded { value in place.center = moved(center, by: value.translation) }
                    .simultaneously(with:
                        MagnifyGesture()
                            .updating($pinched) { value, state, _ in state = value.magnification }
                            .onEnded { value in
                                place.scale = (place.scale * value.magnification)
                                    .clamped(to: CaptureScreenMath.previewScaleRange)
                            }
                    )
            )
            .onChange(of: containerSize) { _, newSize in
                if let center = place.center {
                    place.center = CaptureScreenMath.clampPreviewPosition(center, in: newSize)
                }
            }
    }

    private func moved(_ center: CGPoint, by distance: CGSize) -> CGPoint {
        CaptureScreenMath.clampPreviewPosition(
            CGPoint(x: center.x + distance.width, y: center.y + distance.height), in: containerSize)
    }

    private func picture(_ image: UIImage, size: CGSize) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .scaleEffect(x: isMirrored ? -1 : 1, y: 1)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.4), radius: 8, y: 2)
            .overlay(alignment: .topLeading) {
                // The strip below calls its right end "現在" too: this is that moment.
                HStack(spacing: 4) {
                    Circle().fill(Theme.live).frame(width: 7, height: 7)
                    Text("現在").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 7).frame(height: 20)
                .background(.black.opacity(0.6), in: Capsule())
                .padding(6)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("現在的畫面")
            .accessibilityHint("可以拖曳移動、用兩指縮放")
    }
}
