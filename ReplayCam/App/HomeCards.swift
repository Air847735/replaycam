import SwiftUI

/// Large gradient card on the home screen (延遲錄影, 骨架分析):
/// brand pattern on top of the gradient, icon top-left, texts bottom-left.
struct FeatureCard: View {
    enum Size {
        /// Portrait: a fixed 180pt tall card.
        case large
        /// Landscape: a more compact card that fills the space it is given.
        case fluid
    }

    let icon: String
    let title: String
    let subtitle: String
    let gradient: LinearGradient
    let size: Size

    private var isLarge: Bool        { size == .large }
    private var cornerRadius: CGFloat { isLarge ? 22 : 18 }
    private var inset: CGFloat        { isLarge ? 22 : 16 }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Image("tiss_pattern")
                .resizable(resizingMode: .tile)
                .opacity(Theme.cardPatternOpacity)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))

            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: isLarge ? 28 : 22))
                    .foregroundColor(.white)
                Spacer()
                VStack(alignment: .leading, spacing: isLarge ? 4 : 3) {
                    Text(title)
                        .font(isLarge ? .title2.bold() : .headline.bold())
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.75))
                }
            }
            .padding(inset)
            .frame(maxWidth: .infinity, maxHeight: isLarge ? nil : .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: isLarge ? nil : .infinity)
        .frame(height: isLarge ? 180 : nil)
        .background(gradient, in: RoundedRectangle(cornerRadius: cornerRadius))
    }
}

/// Small glass card on the home screen (日期記錄, 設定): icon top, texts bottom.
struct GlassCard: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundColor(.white.opacity(0.85))
            Spacer()
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.55))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .glassSurface()
    }
}
