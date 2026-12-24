import SwiftUI

/// A folder in the row at the top of the library.
struct FolderCard: View {
    let folder: ClipFolder
    @ObservedObject private var store = ClipStore.shared
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "folder.fill").font(.system(size: 22)).foregroundStyle(Theme.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(folder.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(contents).font(.caption).foregroundStyle(Theme.inkSoft)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .padding(12)
        .frame(width: textSize.isAccessibilitySize ? 220 : 138, alignment: .leading)
        .pageCard(cornerRadius: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("資料夾，\(folder.name)，\(contents)")
    }

    private var contents: String {
        let folders = store.subfolders(of: folder).count
        let clips = "\(store.clips(in: folder).count) 個片段"
        return folders == 0 ? clips : "\(clips)、\(folders) 個資料夾"
    }
}

/// The last card of the row: makes a new folder.
struct NewFolderCard: View {
    /// No folders yet: a flat card that takes little room.
    let isAlone: Bool
    let title: String
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = isAlone ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        layout {
            Image(systemName: "folder.badge.plus").font(.system(size: isAlone ? 18 : 22))
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(Theme.tint)
        .padding(12)
        .frame(width: isAlone ? nil : textSize.isAccessibilitySize ? 220 : 128, alignment: .leading)
        .frame(maxHeight: isAlone ? nil : .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(Theme.tint.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

/// Something to be done to a folder that needs a word from the user first.
enum FolderEdit {
    case create(parentID: String?)
    case rename(ClipFolder)
    case delete(ClipFolder)
}

/// The questions behind `FolderEdit`: a name, or "really delete it?".
struct FolderDialogs: ViewModifier {
    @Binding var edit: FolderEdit?
    /// Called after a folder has been deleted.
    let onDelete: (ClipFolder) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(title, isPresented: isAskingForName) {
                TextField("資料夾名稱", text: $name)
                Button("取消", role: .cancel) {}
                Button("確定") { save() }
            }
            .alert(title, isPresented: isAskingToDelete, presenting: folderToDelete) { folder in
                Button("取消", role: .cancel) {}
                Button("刪除", role: .destructive) {
                    ClipStore.shared.deleteFolder(folder)
                    onDelete(folder)
                }
            } message: { _ in
                Text("裡面的影片不會刪除，會回到「未分類」。子資料夾會一起刪除。")
            }
            .onChange(of: edit == nil) { _, _ in
                if case .rename(let folder) = edit { name = folder.name } else { name = "" }
            }
    }

    private var title: String {
        switch edit {
        case .create(let parentID): return parentID == nil ? "新增資料夾" : "新增子資料夾"
        case .rename:               return "重新命名"
        case .delete(let folder):   return "刪除資料夾「\(folder.name)」？"
        case nil:                   return ""
        }
    }

    private var folderToDelete: ClipFolder? {
        if case .delete(let folder) = edit { return folder } else { return nil }
    }

    private var isAskingToDelete: Binding<Bool> {
        Binding(get: { folderToDelete != nil }, set: { if !$0 { edit = nil } })
    }

    private var isAskingForName: Binding<Bool> {
        Binding(get: { edit != nil && folderToDelete == nil }, set: { if !$0 { edit = nil } })
    }

    private func save() {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        switch edit {
        case .create(let parentID): ClipStore.shared.createFolder(name: name, parentID: parentID)
        case .rename(let folder):   ClipStore.shared.renameFolder(folder, to: name)
        default: break
        }
    }
}
