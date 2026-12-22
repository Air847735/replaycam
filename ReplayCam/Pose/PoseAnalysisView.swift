import SwiftUI

struct PoseAnalysisView: View {
    @State private var selectedClip: SavedClip?

    var body: some View {
        DateLibraryView(
            onSelectClip: { clip in selectedClip = clip },
            navigationTitle: "骨架分析",
            // An imported video opens its analysis straight away, like a tapped clip.
            onImportedClip: { clip in selectedClip = clip },
            emptyTitle: "還沒有可分析的影片",
            emptyMessage: "去拍攝頁面錄一段，或從上方匯入影片"
        )
        .fullScreenCover(item: $selectedClip) { clip in
            PoseAnalysisResultView(clip: clip)
        }
    }
}
