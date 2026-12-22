import SwiftUI

// Rows and row styling shared by the library lists.

// MARK: - Folder row

struct FolderRow: View {
    @ObservedObject private var store = ClipStore.shared
    let folder: ClipFolder

    var body: some View {
        let count = store.clips(in: folder).count
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .font(.system(size: 24))
                .foregroundColor(.yellow.opacity(0.85))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(folder.name)
                    .font(.headline)
                    .foregroundColor(.white)
                Text("\(count) 個片段")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Date group row

struct DateGroupRow: View {
    let group: DateGroup
    let totalDuration: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(group.displayDate)
                .font(.headline)
                .foregroundColor(.white)
            HStack(spacing: 6) {
                Label("\(group.clips.count) 個片段", systemImage: "film.stack")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.65))
                if let dur = totalDuration, dur > 0 {
                    Text("·").foregroundColor(.white.opacity(0.4)).font(.caption)
                    Label(TimeFormat.duration(dur), systemImage: "clock")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.65))
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Section header

/// Section title in the library lists ("資料夾", "未分類", …).
struct LibrarySectionHeader: View {
    private let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .foregroundColor(.white.opacity(0.5))
            .font(.caption).textCase(nil)
    }
}

// MARK: - Row styling

extension View {
    /// Glass list row on the brand background.
    func libraryRow() -> some View {
        self
            .listRowBackground(Theme.rowFill)
            .listRowSeparatorTint(Theme.rowSeparator)
    }
}
