import Foundation
import Combine

// MARK: - Models

nonisolated struct SavedClip: Identifiable {
    var id: String { url.lastPathComponent }
    let url: URL
    let date: Date

    /// Brought in from Photos or Files rather than recorded here.
    var isImported: Bool { ClipImporter.isImportedFileName(id) }
}

nonisolated struct ClipFolder: Identifiable, Codable {
    let id: String
    var name: String
    let createdDate: Date
    var parentID: String?   // nil = root level

    init(name: String, parentID: String? = nil) {
        self.id          = UUID().uuidString
        self.name        = name
        self.createdDate = Date()
        self.parentID    = parentID
    }
}

// MARK: - ClipStore

@MainActor
final class ClipStore: ObservableObject {
    static let shared = ClipStore()

    @Published var clips:   [SavedClip]  = []
    /// False until the folder has been read for the first time.
    @Published private(set) var hasLoaded = false
    @Published var folders: [ClipFolder] = []

    // clipID (filename) → folderID
    @Published private(set) var clipFolderMap: [String: String] = [:]

    private static let favoritesKey    = "favoriteClipIDs"
    private static let foldersKey      = "clipFolders"
    private static let folderMapKey    = "clipFolderMap"

    @Published private(set) var favoriteIDs: Set<String> = []

    // MARK: - Directory

    static nonisolated var clipsDirectory: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ReplayCamClips", isDirectory: true)
    }

    // MARK: - Which files are clips

    /// The file types the library lists: what the app records (`.mp4`) and what an
    /// imported video may be (`.mov`, `.m4v`). Upper or lower case.
    static nonisolated let clipFileExtensions: Set<String> = ["mp4", "mov", "m4v"]

    static nonisolated func isClipFile(_ url: URL) -> Bool {
        clipFileExtensions.contains(url.pathExtension.lowercased())
    }

    /// Every clip in `directory`, newest first.
    static nonisolated func listClips(in directory: URL) -> [SavedClip] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey],
            options: .skipsHiddenFiles
        ) else { return [] }
        return files
            .filter(isClipFile)
            .map { url in
                let values = try? url.resourceValues(forKeys: [.creationDateKey])
                return SavedClip(url: url, date: values?.creationDate ?? Date())
            }
            .sorted { $0.date > $1.date }
    }

    /// Moves a finished video file into the library as `<name>.<extension>`; if that
    /// name is taken, as `<name>_2`, `<name>_3`, and so on. The move itself finds out
    /// whether a name is free, so two files can never end up with the same one, and a
    /// file that is already there is never touched.
    static nonisolated func moveIntoLibrary(_ file: URL, directory: URL = clipsDirectory, name: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var taken: Error = CocoaError(.fileWriteFileExists)
        for number in 1...999 {
            let unique = number == 1 ? name : "\(name)_\(number)"
            let destination = directory.appendingPathComponent("\(unique).\(file.pathExtension)")
            do {
                try fm.moveItem(at: file, to: destination)
                return destination
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                taken = error
            }
        }
        throw taken
    }

    // MARK: - Init

    private init() {
        loadFavorites()
        loadFolders()
        // Directory creation + scan are both I/O — run off the main thread
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(
                at: ClipStore.clipsDirectory, withIntermediateDirectories: true
            )
            await self.refreshAsync()
        }
    }

    // MARK: - Clips

    func refresh() { Task { await refreshAsync() } }

    func delete(_ clip: SavedClip) {
        try? FileManager.default.removeItem(at: clip.url)
        clips.removeAll { $0.id == clip.id }
        favoriteIDs.remove(clip.id)
        clipFolderMap.removeValue(forKey: clip.id)
        saveFavorites()
        saveFolderMap()
    }

    /// Lists a clip just made from another one, and puts it into the same folder.
    func add(_ clip: SavedClip, nextTo original: SavedClip) {
        clips.append(clip)
        clips.sort { $0.date > $1.date }
        if let folder = clipFolderMap[original.id] { assignClips([clip.id], to: folder) }
    }

    // MARK: - Favourites

    func isFavorite(_ clip: SavedClip) -> Bool { favoriteIDs.contains(clip.id) }

    func toggleFavorite(_ clip: SavedClip) {
        if favoriteIDs.contains(clip.id) { favoriteIDs.remove(clip.id) }
        else { favoriteIDs.insert(clip.id) }
        saveFavorites()
    }

    func setFavorite(_ isFavorite: Bool, for clips: [SavedClip]) {
        let ids = clips.map(\.id)
        if isFavorite { favoriteIDs.formUnion(ids) } else { favoriteIDs.subtract(ids) }
        saveFavorites()
    }

    // MARK: - Folders

    // MARK: - Folder hierarchy helpers

    var rootFolders: [ClipFolder] { folders.filter { $0.parentID == nil } }

    func subfolders(of folder: ClipFolder) -> [ClipFolder] {
        folders.filter { $0.parentID == folder.id }
    }

    @discardableResult
    func createFolder(name: String, parentID: String? = nil) -> ClipFolder {
        let folder = ClipFolder(name: name, parentID: parentID)
        folders.append(folder)
        saveFolders()
        return folder
    }

    func renameFolder(_ folder: ClipFolder, to name: String) {
        guard let idx = folders.firstIndex(where: { $0.id == folder.id }) else { return }
        folders[idx].name = name
        saveFolders()
    }

    func deleteFolder(_ folder: ClipFolder) {
        // Recursively delete all subfolders first
        for sub in subfolders(of: folder) { deleteFolder(sub) }
        var map = clipFolderMap
        for key in map.keys where map[key] == folder.id {
            map.removeValue(forKey: key)
        }
        clipFolderMap = map   // full reassignment triggers @Published willSet
        folders.removeAll { $0.id == folder.id }
        saveFolders()
        saveFolderMap()
    }

    /// Assign a set of clip IDs to a folder (pass nil to unassign).
    func assignClips(_ clipIDs: Set<String>, to folderID: String?) {
        var map = clipFolderMap
        for id in clipIDs {
            if let folderID { map[id] = folderID }
            else            { map.removeValue(forKey: id) }
        }
        clipFolderMap = map   // full reassignment triggers @Published willSet
        saveFolderMap()
    }

    func folderID(for clip: SavedClip) -> String? { clipFolderMap[clip.id] }

    func clips(in folder: ClipFolder) -> [SavedClip] {
        clips.filter { clipFolderMap[$0.id] == folder.id }
    }

    var unassignedClips: [SavedClip] {
        clips.filter { clipFolderMap[$0.id] == nil }
    }

    // MARK: - Private persistence

    /// How much room the files in a folder take.
    nonisolated static func bytesUsed(in directory: URL) async -> Int64 {
        let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
        return (files ?? []).reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }

    private func refreshAsync() async {
        let dir = Self.clipsDirectory
        let newClips: [SavedClip] = await Task.detached(priority: .utility) {
            ClipStore.listClips(in: dir)
        }.value
        self.clips = newClips
        if !hasLoaded { hasLoaded = true }
    }

    private func loadFavorites() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.favoritesKey) ?? []
        favoriteIDs = Set(saved)
    }

    private func saveFavorites() {
        UserDefaults.standard.set(Array(favoriteIDs), forKey: Self.favoritesKey)
    }

    private func loadFolders() {
        if let data = UserDefaults.standard.data(forKey: Self.foldersKey),
           let decoded = try? JSONDecoder().decode([ClipFolder].self, from: data) {
            folders = decoded
        }
        if let dict = UserDefaults.standard.dictionary(forKey: Self.folderMapKey)
            as? [String: String] {
            clipFolderMap = dict
        }
    }

    private func saveFolders() {
        if let data = try? JSONEncoder().encode(folders) {
            UserDefaults.standard.set(data, forKey: Self.foldersKey)
        }
    }

    private func saveFolderMap() {
        UserDefaults.standard.set(clipFolderMap, forKey: Self.folderMapKey)
    }
}
