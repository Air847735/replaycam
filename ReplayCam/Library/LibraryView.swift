import SwiftUI

/// The clip library: the folders at the top, below them all clips, day by day.
///
/// The same page shows the inside of a folder (`folder` given), and is used to choose
/// one clip for something else (`onSelectClip` given).
struct LibraryView: View {
    /// Nil: everything.
    var folder: ClipFolder?
    /// How many folders deep this page is.
    var depth = 0
    /// What tapping a clip does. Nil: it is played.
    var onSelectClip: ((SavedClip) -> Void)?
    var title = "片段庫"
    /// Called with a video the user has just imported. Giving this puts the "匯入影片"
    /// card at the top; nil = no import here.
    var onImportedClip: ((SavedClip) -> Void)?
    /// What the page says while the library is empty.
    var emptyTitle = "還沒有片段"
    var emptyMessage = "拍攝時按「儲存」，影片就會出現在這裡。"

    @ObservedObject private var store = ClipStore.shared
    @Environment(\.clipAnalysisPage) private var analysisPage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var filter: ClipScope = .all
    @State private var totals = DayTotals()
    @State private var isImporting = false
    /// The clips ticked so far; nil while not selecting.
    @State private var selection: Set<String>?
    /// Columns more or fewer than usual, set by pinching.
    @State private var columnOffset = 0
    @GestureState private var pinch: CGFloat = 1

    @State private var playedClip: SavedClip?
    @State private var analysedClip: SavedClip?
    @State private var clipsToShare: ClipSelection?
    @State private var clipsToMove: ClipSelection?
    @State private var clipsToDelete: ClipSelection?
    @State private var folderEdit: FolderEdit?

    private static let spacing: CGFloat = 4
    private static let deepestFolder = 5

    var body: some View {
        // What is shown is worked out once per update.
        let shown = ClipGrouping.clips(store.clips, in: scope, folderMap: store.clipFolderMap, favoriteIDs: store.favoriteIDs)
        let days = ClipGrouping.dateGroups(from: shown)

        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let onImportedClip {
                        ClipImportCard(isImporting: $isImporting, onImported: onImportedClip)
                            .padding(.horizontal, Theme.pageMargin)
                    }
                    // Stays where it is while selecting, so the clips do not jump.
                    folderRow
                        .disabled(selection != nil)
                        .opacity(selection == nil ? 1 : 0.4)
                    if folder == nil, !store.clips.isEmpty { filterPicker }

                    if days.isEmpty {
                        emptyState
                    } else {
                        grid(days, width: geo.size.width)
                    }
                }
                .padding(.vertical, 12)
            }
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($pinch) { value, state, _ in state = value.magnification }
                    .onEnded { value in
                        columnOffset = columnCount(for: geo.size.width, pinch: value.magnification) - usualColumns(for: geo.size.width)
                    }
            )
        }
        .background(Theme.page.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            if let selection {
                let ticked = shown.filter { selection.contains($0.id) }
                SelectionBar(clips: ticked,
                             areAllFavourites: !ticked.isEmpty && ticked.allSatisfy(store.isFavorite),
                             onShare: { clipsToShare = ClipSelection(ticked) },
                             onMove: { clipsToMove = ClipSelection(ticked) },
                             onFavourite: { store.setFavorite(!ticked.allSatisfy(store.isFavorite), for: ticked) },
                             onDelete: { clipsToDelete = ClipSelection(ticked) })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay { if isImporting { ImportingOverlay() } }
        .navigationTitle(pageTitle)
        // Not the large title: on iOS 26 the bar's background covers it.
        .navigationBarTitleDisplayMode(.inline)
        // One plain band with the day's title below it, instead of pictures shining through.
        .toolbarBackground(Theme.page, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        // Said outright: iOS 26 otherwise turns the title white when dark pictures pass
        // under it, whatever the background.
        .toolbarColorScheme(colorScheme, for: .navigationBar)
        // Nothing else can be done while a video is being imported — going back included.
        .navigationBarBackButtonHidden(isImporting || selection != nil)
        .toolbar { toolbar(shown: shown) }
        .modifier(ClipDialogs(toShare: $clipsToShare, toMove: $clipsToMove, toDelete: $clipsToDelete) { selection = nil })
        .modifier(FolderDialogs(edit: $folderEdit) { deleted in
            if deleted.id == folder?.id { dismiss() }
        })
        .fullScreenCover(item: $playedClip) { clip in PlayerView(url: clip.url) }
        .fullScreenCover(item: $analysedClip) { clip in analysisPage?(clip) }
        // Runs again whenever a listed day's clips change: a clip saved, imported,
        // deleted or moved to a folder, or another filter chosen.
        .task(id: ClipGrouping.countedClips(in: days)) {
            for day in totals.needingCount(among: days) {
                let seconds = await ClipGrouping.totalDuration(of: day.clips)
                guard !Task.isCancelled else { return }
                totals.set(seconds, for: day)
            }
        }
    }

    private var scope: ClipScope { folder.map { .folder($0.id) } ?? filter }

    private var pageTitle: String {
        if let selection { return selection.isEmpty ? "選取片段" : "已選取 \(selection.count) 個" }
        guard let folder else { return title }
        // Renaming it changes the title at once.
        return store.folders.first { $0.id == folder.id }?.name ?? folder.name
    }

    // MARK: - Top of the page

    @ViewBuilder private var folderRow: some View {
        let folders = folder.map(store.subfolders) ?? store.rootFolders
        let canAdd = depth < Self.deepestFolder && onSelectClip == nil
        if !folders.isEmpty || canAdd {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(folders) { item in
                        NavigationLink(destination: LibraryView(folder: item, depth: depth + 1, onSelectClip: onSelectClip)) {
                            FolderCard(folder: item)
                        }
                        .buttonStyle(PressedStyle())
                        .contextMenu {
                            Button { folderEdit = .rename(item) } label: { Label("重新命名", systemImage: "pencil") }
                            Button(role: .destructive) { folderEdit = .delete(item) } label: { Label("刪除資料夾", systemImage: "trash") }
                                .tint(Theme.danger)
                        }
                    }
                    if canAdd {
                        Button { folderEdit = .create(parentID: folder?.id) } label: {
                            NewFolderCard(isAlone: folders.isEmpty, title: folder == nil ? "新增資料夾" : "新增子資料夾")
                        }
                        .buttonStyle(PressedStyle())
                    }
                }
                .padding(.horizontal, Theme.pageMargin)
            }
        }
    }

    private var filterPicker: some View {
        Picker("顯示", selection: $filter) {
            Text("全部").tag(ClipScope.all)
            Text("未分類").tag(ClipScope.unassigned)
            Text("最愛").tag(ClipScope.favourites)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 480)
        .padding(.horizontal, Theme.pageMargin)
    }

    // MARK: - The clips

    private func grid(_ days: [DateGroup], width: CGFloat) -> some View {
        let count = columnCount(for: width, pinch: pinch)
        let columns = Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: count)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: Self.spacing, pinnedViews: .sectionHeaders) {
            ForEach(days) { day in
                Section {
                    ForEach(day.clips) { clip in cell(clip) }
                } header: {
                    DayHeader(day: day, seconds: totals.seconds(for: day))
                }
            }
        }
        .padding(.horizontal, Theme.pageMargin)
        .animation(.snappy(duration: 0.25), value: count)
    }

    private func usualColumns(for width: CGFloat) -> Int { max(3, Int(width / 130)) }

    private func columnCount(for width: CGFloat, pinch: CGFloat) -> Int {
        let usual = usualColumns(for: width)
        return Int((CGFloat(usual + columnOffset) / max(pinch, 0.1)).rounded()).clamped(to: 2...usual + 2)
    }

    private func cell(_ clip: SavedClip) -> some View {
        ClipCell(clip: clip, isTicked: selection.map { $0.contains(clip.id) })
            .onTapGesture { tap(clip) }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { tap(clip) }
            .contextMenu {
                if selection == nil {
                    if analysisPage != nil, onSelectClip == nil {
                        Button { analysedClip = clip } label: { Label("骨架分析", systemImage: "figure.run") }
                    }
                    Button { store.toggleFavorite(clip) } label: {
                        store.isFavorite(clip) ? Label("取消最愛", systemImage: "star.slash") : Label("加入最愛", systemImage: "star")
                    }
                    Button { clipsToMove = ClipSelection([clip]) } label: { Label("移至資料夾", systemImage: "folder") }
                    Button { clipsToShare = ClipSelection([clip]) } label: { Label("匯出影片", systemImage: "square.and.arrow.up") }
                    Divider()
                    Button(role: .destructive) { clipsToDelete = ClipSelection([clip]) } label: { Label("刪除", systemImage: "trash") }
                        .tint(Theme.danger)
                }
            }
    }

    private func tap(_ clip: SavedClip) {
        if var ticked = selection {
            if ticked.remove(clip.id) == nil { ticked.insert(clip.id) }
            selection = ticked
        } else if let onSelectClip {
            onSelectClip(clip)
        } else {
            playedClip = clip
        }
    }

    @ViewBuilder private var emptyState: some View {
        Group {
            if !store.hasLoaded {
                Color.clear
            } else if store.clips.isEmpty {
                ContentUnavailableView(emptyTitle, systemImage: "film.stack", description: Text(emptyMessage))
            } else if folder != nil {
                ContentUnavailableView("這個資料夾沒有片段", systemImage: "folder",
                                       description: Text("在片段庫按「選取」，再按「移至資料夾」。"))
            } else if filter == .favourites {
                ContentUnavailableView("還沒有最愛的片段", systemImage: "star",
                                       description: Text("點縮圖右上角的星星，就會出現在這裡。"))
            } else {
                ContentUnavailableView("沒有未分類的片段", systemImage: "checkmark.circle",
                                       description: Text("所有片段都已經放進資料夾。"))
            }
        }
        .padding(.top, 40)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder private func toolbar(shown: [SavedClip]) -> some ToolbarContent {
        if let selection {
            ToolbarItem(placement: .topBarLeading) {
                let hasAll = !shown.isEmpty && selection.count == shown.count
                Button(hasAll ? "取消全選" : "全選") { self.selection = hasAll ? [] : Set(shown.map(\.id)) }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { withAnimation(.snappy(duration: 0.25)) { self.selection = nil } }.fontWeight(.semibold)
            }
        } else if onSelectClip == nil {
            ToolbarItem(placement: .topBarTrailing) {
                Button("選取") { withAnimation(.snappy(duration: 0.25)) { self.selection = [] } }
                    .disabled(shown.isEmpty)
            }
            if let folder {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { folderEdit = .rename(folder) } label: { Label("重新命名", systemImage: "pencil") }
                        Button(role: .destructive) { folderEdit = .delete(folder) } label: { Label("刪除資料夾", systemImage: "trash") }
                            .tint(Theme.danger)
                    } label: {
                        Label("資料夾選項", systemImage: "ellipsis")
                    }
                }
            }
        }
    }
}

// MARK: - The analysis page

/// The page that analyses a clip. `Library/` does not know about `Pose/`, so `App/` hands
/// it in; nil = no such page, and nothing offers it.
private struct ClipAnalysisPageKey: EnvironmentKey {
    static let defaultValue: ((SavedClip) -> AnyView)? = nil
}

extension EnvironmentValues {
    var clipAnalysisPage: ((SavedClip) -> AnyView)? {
        get { self[ClipAnalysisPageKey.self] }
        set { self[ClipAnalysisPageKey.self] = newValue }
    }
}
