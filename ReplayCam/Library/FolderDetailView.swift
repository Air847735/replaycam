import SwiftUI

// MARK: - Folder detail (clips in folder grouped by date)

struct FolderDetailView: View {
    let folder: ClipFolder
    var depth: Int = 1
    var onSelectClip: ((SavedClip) -> Void)? = nil
    @ObservedObject private var store = ClipStore.shared
    @State private var totals = DayTotals()
    @State private var showRename       = false
    @State private var newName          = ""
    @State private var showCreateSub    = false
    @State private var newSubFolderName = ""
    @Environment(\.dismiss) private var dismiss

    private var subfolders: [ClipFolder] { store.subfolders(of: folder) }
    private var groups: [DateGroup]      { ClipGrouping.dateGroups(from: store.clips(in: folder)) }
    private var isEmpty: Bool            { subfolders.isEmpty && groups.isEmpty }

    var body: some View {
        ZStack {
            BrandBackground()

            if isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "folder")
                        .font(.system(size: 52))
                        .foregroundColor(.white.opacity(0.4))
                    Text("資料夾是空的")
                        .font(.headline).foregroundColor(.white)
                    Text("可新增子資料夾，或在片段選取模式中移入片段")
                        .font(.caption).foregroundColor(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    // ── Subfolders ──────────────────────────────────────
                    if !subfolders.isEmpty {
                        Section {
                            ForEach(subfolders) { sub in
                                NavigationLink(destination: FolderDetailView(folder: sub, depth: depth + 1, onSelectClip: onSelectClip)) {
                                    FolderRow(folder: sub)
                                }
                                .libraryRow()
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        store.deleteFolder(sub)
                                    } label: { Label("刪除", systemImage: "trash") }
                                }
                            }
                        } header: {
                            LibrarySectionHeader("子資料夾")
                        }
                    }

                    // ── Clips by date ────────────────────────────────────
                    if !groups.isEmpty {
                        Section {
                            ForEach(groups) { group in
                                NavigationLink(destination: DayDetailView(group: group, folderID: folder.id, onSelectClip: onSelectClip)) {
                                    DateGroupRow(group: group, totalDuration: totals.seconds(for: group))
                                }
                                .libraryRow()
                            }
                        } header: {
                            LibrarySectionHeader("片段")
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle(folder.name)
        .brandNavigationBar()
        .toolbar {
            if depth < 5 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newSubFolderName = ""
                        showCreateSub = true
                    } label: {
                        Image(systemName: "folder.badge.plus")
                            .foregroundColor(.white)
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        newName = folder.name
                        showRename = true
                    } label: { Label("重新命名", systemImage: "pencil") }

                    Button(role: .destructive) {
                        store.deleteFolder(folder)
                        dismiss()
                    } label: { Label("刪除資料夾", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundColor(.white)
                }
            }
        }
        .alert("新增子資料夾", isPresented: $showCreateSub) {
            TextField("資料夾名稱", text: $newSubFolderName)
            Button("新增") {
                let name = newSubFolderName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { store.createFolder(name: name, parentID: folder.id) }
            }
            Button("取消", role: .cancel) {}
        }
        .alert("重新命名", isPresented: $showRename) {
            TextField("資料夾名稱", text: $newName)
            Button("確定") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { store.renameFolder(folder, to: name) }
            }
            Button("取消", role: .cancel) {}
        }
        // Runs again whenever a listed day's clips change.
        .task(id: ClipGrouping.countedClips(in: groups)) {
            for group in totals.needingCount(among: groups) {
                let seconds = await ClipGrouping.totalDuration(of: group.clips)
                guard !Task.isCancelled else { return }
                totals.set(seconds, for: group)
            }
        }
    }
}
