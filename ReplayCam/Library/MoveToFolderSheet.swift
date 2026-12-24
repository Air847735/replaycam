import SwiftUI

/// Asks which folder clips should go to.
struct MoveToFolderSheet: View {
    let clipIDs: Set<String>
    let onDone: () -> Void

    @ObservedObject private var store = ClipStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var isNamingFolder = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(rows(of: store.rootFolders, level: 0), id: \.folder.id) { row in
                        Button { move(to: row.folder.id) } label: {
                            Label(row.folder.name, systemImage: "folder.fill")
                                .foregroundStyle(Theme.ink)
                                .padding(.leading, CGFloat(row.level) * 22)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                    }
                    Button { newName = ""; isNamingFolder = true } label: {
                        Label("新增資料夾", systemImage: "folder.badge.plus")
                    }
                }
                Section {
                    Button { move(to: nil) } label: {
                        Label("移出資料夾（未分類）", systemImage: "tray").foregroundStyle(Theme.ink)
                    }
                }
            }
            .navigationTitle("移至資料夾")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
            }
            .alert("新增資料夾", isPresented: $isNamingFolder) {
                TextField("資料夾名稱", text: $newName)
                Button("取消", role: .cancel) {}
                Button("新增並移入") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { move(to: store.createFolder(name: name).id) }
                }
            }
        }
        .tint(Theme.tint)
        .presentationDetents([.medium, .large])
    }

    /// Every folder with how deep it lies, in the order they are listed.
    private func rows(of folders: [ClipFolder], level: Int) -> [(folder: ClipFolder, level: Int)] {
        folders.flatMap { [($0, level)] + rows(of: store.subfolders(of: $0), level: level + 1) }
    }

    private func move(to folderID: String?) {
        store.assignClips(clipIDs, to: folderID)
        dismiss()
        onDone()
    }
}
