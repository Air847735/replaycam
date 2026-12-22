import SwiftUI

// MARK: - Move to folder sheet

struct MoveToFolderSheet: View {
    let clipIDs: Set<String>
    let onDone: () -> Void

    @ObservedObject private var store = ClipStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Button {
                    store.assignClips(clipIDs, to: nil)
                    onDone(); dismiss()
                } label: {
                    Label("移出資料夾（未分類）", systemImage: "xmark.circle")
                        .foregroundColor(.primary)
                }

                if store.folders.isEmpty {
                    Text("尚未建立任何資料夾\n請先在日期記錄頁面新增資料夾")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                } else {
                    FolderPickerRows(folders: store.rootFolders, indent: 0) { folder in
                        store.assignClips(clipIDs, to: folder.id)
                        onDone(); dismiss()
                    }
                }
            }
            .navigationTitle("移至資料夾")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

// Recursive folder rows with indent
private struct FolderPickerRows: View {
    let folders: [ClipFolder]
    let indent: Int
    let onSelect: (ClipFolder) -> Void

    @ObservedObject private var store = ClipStore.shared

    var body: some View {
        ForEach(folders) { folder in
            Button {
                onSelect(folder)
            } label: {
                HStack(spacing: 6) {
                    if indent > 0 {
                        Color.clear.frame(width: CGFloat(indent) * 20)
                        Image(systemName: "arrow.turn.down.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Label(folder.name, systemImage: "folder.fill")
                        .foregroundColor(.primary)
                }
            }
            FolderPickerRows(
                folders: store.subfolders(of: folder),
                indent: indent + 1,
                onSelect: onSelect
            )
        }
    }
}
