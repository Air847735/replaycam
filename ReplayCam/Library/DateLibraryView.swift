import SwiftUI

// MARK: - Date library (top level)

enum LibraryDisplayMode: String, CaseIterable {
    case folder = "資料夾"
    case date   = "日期"
}

struct DateLibraryView: View {
    var onSelectClip: ((SavedClip) -> Void)? = nil   // nil = normal PlayerView navigation
    var navigationTitle: String = "日期記錄"
    /// Called with a video the user has just imported. Giving this puts the
    /// "匯入影片" card under the mode picker; nil (the default) = no import here.
    var onImportedClip: ((SavedClip) -> Void)? = nil
    /// What the page says while the library is empty.
    var emptyTitle: String = "還沒有錄製記錄"
    var emptyMessage: String = "去拍攝頁面開始錄製並儲存片段"

    @ObservedObject private var store = ClipStore.shared
    @State private var isImporting = false
    @State private var displayMode: LibraryDisplayMode = .folder
    @State private var totals = DayTotals()
    @State private var showCreateFolder = false
    @State private var newFolderName    = ""

    private var unassignedGroups: [DateGroup] { ClipGrouping.dateGroups(from: store.unassignedClips) }
    private var allGroups:        [DateGroup] { ClipGrouping.dateGroups(from: store.clips) }
    /// The days listed in the current mode.
    private var shownGroups:      [DateGroup] { displayMode == .folder ? unassignedGroups : allGroups }

    var body: some View {
        ZStack {
            BrandBackground()

            VStack(spacing: 0) {
                // Mode picker
                Picker("顯示方式", selection: $displayMode) {
                    ForEach(LibraryDisplayMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if let onImportedClip {
                    ClipImportCard(isImporting: $isImporting, onImported: onImportedClip)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                }

                if displayMode == .folder {
                    folderView
                } else {
                    dateView
                }
            }

            if isImporting { ImportingOverlay() }
        }
        .navigationTitle(navigationTitle)
        .brandNavigationBar()
        // Nothing else can be done while a video is being imported — going back included.
        .navigationBarBackButtonHidden(isImporting)
        .toolbar {
            if displayMode == .folder {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newFolderName = ""
                        showCreateFolder = true
                    } label: {
                        Image(systemName: "folder.badge.plus")
                            .foregroundColor(.white)
                    }
                    .disabled(isImporting)
                }
            }
        }
        .alert("新增資料夾", isPresented: $showCreateFolder) {
            TextField("資料夾名稱", text: $newFolderName)
            Button("新增") {
                let name = newFolderName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { store.createFolder(name: name) }
            }
            Button("取消", role: .cancel) {}
        }
        // Runs again whenever a listed day's clips change: a clip saved, imported,
        // deleted or moved to a folder, or the other mode chosen.
        .task(id: ClipGrouping.countedClips(in: shownGroups)) {
            for group in totals.needingCount(among: shownGroups) {
                let seconds = await ClipGrouping.totalDuration(of: group.clips)
                guard !Task.isCancelled else { return }
                totals.set(seconds, for: group)
            }
        }
    }

    // MARK: - Folder mode

    private var folderView: some View {
        List {
            Section {
                ForEach(store.rootFolders) { folder in
                    NavigationLink(destination: FolderDetailView(folder: folder, onSelectClip: onSelectClip)) {
                        FolderRow(folder: folder)
                    }
                    .libraryRow()
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            store.deleteFolder(folder)
                        } label: { Label("刪除", systemImage: "trash") }
                    }
                }

                Button {
                    newFolderName = ""
                    showCreateFolder = true
                } label: {
                    Label("新增資料夾", systemImage: "folder.badge.plus")
                        .foregroundColor(.white.opacity(0.75))
                }
                .listRowBackground(Theme.rowFillSubtle)
            } header: {
                LibrarySectionHeader("資料夾")
            }

            if !unassignedGroups.isEmpty {
                Section {
                    ForEach(unassignedGroups) { group in
                        NavigationLink(destination: DayDetailView(group: group, onSelectClip: onSelectClip)) {
                            DateGroupRow(group: group, totalDuration: totals.seconds(for: group))
                        }
                        .libraryRow()
                    }
                } header: {
                    LibrarySectionHeader("未分類")
                }
            }

            if store.rootFolders.isEmpty && store.clips.isEmpty { emptyState.listRowBackground(Color.clear) }
        }
        .scrollContentBackground(.hidden)
        .listStyle(.insetGrouped)
    }

    // MARK: - Date mode

    private var dateView: some View {
        Group {
            if allGroups.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(allGroups) { group in
                    NavigationLink(destination: DayDetailView(group: group, showAllClips: true, onSelectClip: onSelectClip)) {
                        DateGroupRow(group: group, totalDuration: totals.seconds(for: group))
                    }
                    .libraryRow()
                }
                .scrollContentBackground(.hidden)
                .listStyle(.insetGrouped)
            }
        }
    }

    // MARK: - Helpers

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 52))
                .foregroundColor(.white.opacity(0.4))
            Text(emptyTitle)
                .font(.headline).foregroundColor(.white)
            Text(emptyMessage)
                .font(.caption).foregroundColor(.white.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}
