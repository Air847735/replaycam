import SwiftUI

// MARK: - Day detail

struct DayDetailView: View {
    let group: DateGroup
    var folderID: String?    = nil
    var showAllClips: Bool   = false
    var onSelectClip: ((SavedClip) -> Void)? = nil   // override default PlayerView navigation

    @ObservedObject private var store = ClipStore.shared

    @State private var selectedClip: SavedClip?
    @State private var columnCount:  Int = 3
    @GestureState private var pinchScale: CGFloat = 1.0
    @State private var isSelecting   = false
    @State private var selectedIDs:  Set<String> = []
    @State private var showShareSheet    = false
    @State private var showDeleteConfirm = false
    @State private var showMoveToFolder  = false

    private var liveColumnCount: Int {
        Int((CGFloat(columnCount) / pinchScale).rounded()).clamped(to: 2...5)
    }
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 2), count: liveColumnCount)
    }
    private var scope: ClipScope {
        if showAllClips { return .all }
        if let folderID { return .folder(folderID) }
        return .unassigned
    }
    private var currentClips: [SavedClip] {
        ClipGrouping.clips(onSameDayAs: group.date, from: store.clips, scope: scope,
                           folderMap: store.clipFolderMap, favoriteIDs: store.favoriteIDs)
    }
    private var selectedClips: [SavedClip] {
        currentClips.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            BrandBackground()

            if currentClips.isEmpty {
                Text("這天的片段已全部刪除")
                    .foregroundColor(.white.opacity(0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                ScrollView {
                    Color.clear.frame(height: 0).id("top")
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(currentClips) { clip in
                            ClipCell(
                                clip: clip,
                                isSelectMode: isSelecting,
                                isSelected: selectedIDs.contains(clip.id)
                            )
                            .onTapGesture {
                                if isSelecting {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        if selectedIDs.contains(clip.id) { selectedIDs.remove(clip.id) }
                                        else { selectedIDs.insert(clip.id) }
                                    }
                                } else if let handler = onSelectClip {
                                    handler(clip)
                                } else {
                                    selectedClip = clip
                                }
                            }
                            .contextMenu {
                                if !isSelecting {
                                    let title = clip.date.formatted(.dateTime.month().day().hour().minute())
                                    let preview = SharePreview(title, icon: Image(systemName: "film"))
                                    ShareLink(item: clip.url, preview: preview) {
                                        Label("匯出影片", systemImage: "square.and.arrow.up")
                                    }
                                    Divider()
                                    Button(role: .destructive) { store.delete(clip) } label: {
                                        Label("刪除", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, isSelecting ? 80 : 0)
                }
                .simultaneousGesture(
                    MagnificationGesture()
                        .updating($pinchScale) { value, state, _ in state = value }
                        .onEnded { finalScale in
                            columnCount = Int((CGFloat(columnCount) / finalScale).rounded())
                                .clamped(to: 2...5)
                        }
                )
                .animation(.spring(response: 0.2, dampingFraction: 0.75), value: liveColumnCount)
                .onChange(of: store.favoriteIDs) { _ in
                    withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo("top", anchor: .top) }
                }
                } // ScrollViewReader
            }

            if isSelecting {
                selectionActionBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationTitle(group.displayDate)
        .brandNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isSelecting ? "取消" : "選取") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isSelecting.toggle()
                        selectedIDs.removeAll()
                    }
                }
                .foregroundColor(.white)
            }
        }
        .fullScreenCover(item: $selectedClip) { clip in PlayerView(url: clip.url) }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: selectedClips.map { $0.url as Any })
        }
        .sheet(isPresented: $showMoveToFolder) {
            MoveToFolderSheet(clipIDs: selectedIDs) {
                selectedIDs.removeAll()
                isSelecting = false
            }
        }
        .confirmationDialog(
            "確定刪除 \(selectedIDs.count) 個片段？",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("刪除", role: .destructive) {
                selectedClips.forEach { store.delete($0) }
                selectedIDs.removeAll()
                isSelecting = false
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var selectionActionBar: some View {
        HStack(spacing: 0) {
            // Export
            actionButton(icon: "square.and.arrow.up", label: "匯出",
                         disabled: selectedIDs.isEmpty) {
                showShareSheet = true
            }

            divider

            // Move to folder
            actionButton(icon: "folder.badge.plus", label: "移至資料夾",
                         disabled: selectedIDs.isEmpty) {
                showMoveToFolder = true
            }

            divider

            // Select all
            actionButton(
                icon: selectedIDs.count == currentClips.count
                    ? "checkmark.circle.fill" : "checkmark.circle",
                label: selectedIDs.count == currentClips.count ? "取消全選" : "全選",
                disabled: false
            ) {
                withAnimation {
                    if selectedIDs.count == currentClips.count { selectedIDs.removeAll() }
                    else { selectedIDs = Set(currentClips.map(\.id)) }
                }
            }

            divider

            // Delete
            actionButton(icon: "trash", label: "刪除",
                         disabled: selectedIDs.isEmpty, destructive: true) {
                showDeleteConfirm = true
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .overlay(Divider(), alignment: .top)
        .overlay(
            Text(selectedIDs.isEmpty ? "尚未選取" : "已選取 \(selectedIDs.count) 個")
                .font(.caption)
                .foregroundColor(.white.opacity(0.7))
                .padding(.top, 6),
            alignment: .top
        )
    }

    private var divider: some View {
        Divider().frame(height: 36).background(Color.white.opacity(0.2))
    }

    private func actionButton(
        icon: String, label: String, disabled: Bool,
        destructive: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 20))
                Text(label).font(.caption2)
            }
            .foregroundColor(
                disabled ? .white.opacity(0.35) :
                destructive ? .red : .white
            )
            .frame(maxWidth: .infinity)
        }
        .disabled(disabled)
    }
}
