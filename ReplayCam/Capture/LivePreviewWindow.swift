import SwiftUI

/// The small window showing the camera right now. Drag to move it, pinch to resize it.
struct LivePreviewWindow: View {
    let image: UIImage?
    let isMirrored: Bool
    /// Size of the area the window can be moved around in.
    let containerSize: CGSize

    /// Where the user left the window; nil until it is first dragged.
    @State private var base: CGPoint? = nil
    @GestureState private var dragTranslation: CGSize = .zero
    @State private var scale: CGFloat = 1.0
    @GestureState private var pinchDelta: CGFloat = 1.0

    var body: some View {
        let base = self.base ?? CaptureScreenMath.defaultPreviewPosition(in: containerSize)
        let livePos = CaptureScreenMath.clampPreviewPosition(
            CGPoint(x: base.x + dragTranslation.width,
                    y: base.y + dragTranslation.height),
            in: containerSize
        )
        let liveScale = (scale * pinchDelta)
            .clamped(to: CaptureScreenMath.previewScaleRange)

        LivePreviewPicture(image: image, isMirrored: isMirrored, scale: liveScale)
            .position(livePos)
            .gesture(
                DragGesture()
                    .updating($dragTranslation) { value, state, _ in
                        state = value.translation
                    }
                    .onEnded { value in
                        self.base = CaptureScreenMath.clampPreviewPosition(
                            CGPoint(x: base.x + value.translation.width,
                                    y: base.y + value.translation.height),
                            in: containerSize
                        )
                    }
                .simultaneously(with:
                    MagnificationGesture()
                        .updating($pinchDelta) { value, state, _ in
                            state = value
                        }
                        .onEnded { value in
                            scale = (scale * value)
                                .clamped(to: CaptureScreenMath.previewScaleRange)
                        }
                )
            )
            .onChange(of: containerSize) { _, newSize in
                if let current = self.base {
                    self.base = CaptureScreenMath.clampPreviewPosition(current, in: newSize)
                }
            }
    }
}

/// The live picture with its border and LIVE badge.
private struct LivePreviewPicture: View {
    let image: UIImage?
    let isMirrored: Bool
    let scale: CGFloat

    var body: some View {
        let base = CaptureScreenMath.previewBaseSize(imageSize: image?.size)
        let w = base.width * scale
        let h = base.height * scale

        ZStack(alignment: .topLeading) {
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(x: isMirrored ? -1 : 1, y: 1)
                        .frame(width: w, height: h)
                        .clipped()
                } else {
                    Color.black.opacity(0.5)
                        .overlay(ProgressView().tint(.white))
                        .frame(width: w, height: h)
                }
            }
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.white.opacity(0.5), lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.45), radius: 8, y: 2)

            // LIVE badge
            HStack(spacing: 4) {
                Circle().fill(Color.red).frame(width: 6, height: 6)
                Text("LIVE")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
            .padding(6)
        }
    }
}
