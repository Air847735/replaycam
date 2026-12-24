import SwiftUI

// The pieces of the clip grid in the library.

/// A day's title, which stays at the top while its clips scroll by.
struct DayHeader: View {
    let day: DateGroup
    /// Total playing time; nil while it is being counted.
    let seconds: Double?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(day.displayDate).font(.headline).foregroundStyle(Theme.ink)
            Spacer()
            Text(summary).font(.footnote.monospacedDigit()).foregroundStyle(Theme.inkSoft)
        }
        .padding(.top, 14).padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(Theme.page)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var summary: String {
        let count = "\(day.clips.count) 個片段"
        guard let seconds, seconds > 0 else { return count }
        return "\(count) · \(TimeFormat.duration(seconds))"
    }
}

/// One clip in the grid. The picture is shown whole: a wide video in a square cell has
/// black above and below rather than its sides cut off.
struct ClipCell: View {
    let clip: SavedClip
    /// Whether it is ticked; nil while not selecting.
    let isTicked: Bool?

    @ObservedObject private var store = ClipStore.shared

    var body: some View {
        let isFavourite = store.isFavorite(clip)
        ClipPicture(clip: clip, contentMode: .fit)
            .aspectRatio(1, contentMode: .fit)
            .overlay { if isTicked == true { Theme.blue.opacity(0.3) } }
            .overlay(alignment: .topTrailing) {
                if let isTicked {
                    Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white, isTicked ? Theme.blue : .white)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .padding(7)
                } else {
                    Button { store.toggleFavorite(clip) } label: {
                        Image(systemName: isFavourite ? "star.fill" : "star")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isFavourite ? Theme.favourite : .white)
                            .frame(width: 26, height: 26)
                            .background(.black.opacity(0.45), in: Circle())
                            .padding(5)
                            // Larger to the finger than to the eye.
                            .frame(width: Theme.touchSize, height: Theme.touchSize, alignment: .topTrailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .overlay(alignment: .bottom) {
                HStack(alignment: .bottom) {
                    // Brought in from Photos or Files rather than recorded here.
                    if clip.isImported { tag("匯入") }
                    Spacer(minLength: 0)
                    tag(clip.date.formatted(.dateTime.hour().minute()))
                }
                .padding(5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                if isTicked == true { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.tint, lineWidth: 3) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenName(isFavourite: isFavourite))
            .accessibilityAddTraits(isTicked == true ? .isSelected : [])
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(.white)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
    }

    private func spokenName(isFavourite: Bool) -> String {
        [clip.isImported ? "匯入的影片" : "片段", clip.date.formatted(.dateTime.hour().minute()), isFavourite ? "最愛" : nil]
            .compactMap { $0 }.joined(separator: "，")
    }
}

/// What can be done with the ticked clips, along the bottom of the page.
struct SelectionBar: View {
    let clips: [SavedClip]
    let areAllFavourites: Bool
    let onShare: () -> Void
    let onMove: () -> Void
    let onFavourite: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            action("匯出", "square.and.arrow.up", onShare)
            action("移至資料夾", "folder", onMove)
            action(areAllFavourites ? "取消最愛" : "加入最愛", areAllFavourites ? "star.slash" : "star", onFavourite)
            action("刪除", "trash", role: .destructive, onDelete)
        }
        .disabled(clips.isEmpty)
        .frame(maxWidth: 560)
        .padding(.horizontal, 8).padding(.top, 8)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) { Divider() }
        .background(.bar)
    }

    private func action(_ title: String, _ icon: String, role: ButtonRole? = nil, _ perform: @escaping () -> Void) -> some View {
        Button(role: role, action: perform) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 20)).frame(height: 24)
                Text(title).font(.caption2)
            }
            .foregroundStyle(clips.isEmpty ? Theme.inkSoft.opacity(0.5) : role == .destructive ? Theme.danger : Theme.tint)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressedStyle())
    }
}
