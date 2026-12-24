import SwiftUI

/// 骨架分析: choose the clip to analyse — the library, with "匯入影片" at the top.
struct PoseAnalysisView: View {
    @State private var selectedClip: SavedClip?

    var body: some View {
        LibraryView(
            onSelectClip: { clip in selectedClip = clip },
            title: "骨架分析",
            // An imported video opens its analysis straight away, like a tapped clip.
            onImportedClip: { clip in selectedClip = clip },
            emptyTitle: "還沒有可分析的影片",
            emptyMessage: "先去拍一段，或從上方匯入影片。"
        )
        .fullScreenCover(item: $selectedClip) { clip in
            PoseAnalysisResultView(clip: clip)
        }
    }
}
