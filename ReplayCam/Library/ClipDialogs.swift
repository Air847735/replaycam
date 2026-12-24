import SwiftUI

/// Clips something is about to be done with.
struct ClipSelection: Identifiable {
    let id = UUID()
    let clips: [SavedClip]
    init(_ clips: [SavedClip]) { self.clips = clips }
}

/// What the library and the player ask before something is done with clips: where to
/// export them, which folder, really delete?
struct ClipDialogs: ViewModifier {
    @Binding var toShare: ClipSelection?
    @Binding var toMove: ClipSelection?
    @Binding var toDelete: ClipSelection?
    /// Called after clips have been moved or deleted.
    let onDone: () -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $toShare) { chosen in
                Group {
                    if chosen.clips.count == 1 { ShareSheet.video(chosen.clips[0].url) }
                    else { ShareSheet(items: chosen.clips.map(\.url)) }
                }
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
            }
            .sheet(item: $toMove) { chosen in
                MoveToFolderSheet(clipIDs: Set(chosen.clips.map(\.id)), onDone: onDone)
            }
            // An alert rather than a confirmation dialog: on iOS 26 a dialog opened by a
            // double tap stays on screen with buttons that no longer do anything.
            .alert("刪除 \(toDelete?.clips.count ?? 0) 個片段？", isPresented: Binding(
                get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }
            ), presenting: toDelete) { chosen in
                Button("取消", role: .cancel) {}
                Button("刪除", role: .destructive) {
                    chosen.clips.forEach(ClipStore.shared.delete)
                    onDone()
                }
            } message: { _ in
                Text("刪掉之後無法復原。已經存到相簿的影片不受影響。")
            }
    }
}
