import CoreTransferable
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Import card

/// The "匯入影片" card and everything behind it: the menu of sources, the system
/// pickers, and the import itself (`ClipImporter`).
///
/// `isImporting` is true while a picked video is being checked and copied; the
/// page showing the card uses it to cover itself with `ImportingOverlay`.
/// `onImported` is called with the new clip once it is in the library.
struct ClipImportCard: View {
    @Binding var isImporting: Bool
    let onImported: (SavedClip) -> Void

    @State private var showPhotoPicker = false
    @State private var showFilePicker = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var failureMessage: String?

    var body: some View {
        // A pull-down menu rather than a confirmation dialog: on iOS 26 a second
        // tap while a dialog is still appearing (a double tap on the card) leaves
        // the dialog on screen with buttons that no longer do anything.
        Menu {
            Section("匯入影片") {
                Button("從相簿選取") { showPhotoPicker = true }
                Button("從檔案選取") { showFilePicker = true }
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.tint)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("匯入影片").font(.headline).foregroundStyle(Theme.ink)
                    Text("從相簿或檔案選一支，最長 60 秒\n只在這台裝置上分析，不會上傳")
                        .font(.footnote).foregroundStyle(Theme.inkSoft)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkSoft)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pageCard()
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        // The system photo picker runs outside the app and needs no photo-library
        // permission; this feature must not ask for one. `.current` hands the
        // video over as it is stored, without converting it.
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedItem,
                      matching: .videos, preferredItemEncoding: .current)
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            pickedItem = nil
            runImport {
                guard let outcome = try? await item.loadTransferable(type: PhotoImportOutcome.self) else {
                    return .failure(.photoLibraryFailed)
                }
                return outcome.result
            }
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.movie]) { result in
            switch result {
            case .success(let url):
                runImport {
                    // A file chosen in the file picker can only be read between these two calls.
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    return await ClipImporter.result(importingFrom: url)
                }
            case .failure(let error):
                failureMessage = ClipImporter.ImportError.copyFailed(reason: error.localizedDescription).errorDescription
            }
        }
        .alert("匯入失敗", isPresented: Binding(get: { failureMessage != nil },
                                              set: { if !$0 { failureMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(failureMessage ?? "")
        }
    }

    /// Runs `work` off the main thread with the page covered, then opens the new
    /// clip or says why it failed.
    private func runImport(_ work: @escaping @Sendable () async -> Result<SavedClip, ClipImporter.ImportError>) {
        guard !isImporting else { return }
        isImporting = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { await work() }.value
            isImporting = false
            switch result {
            case .success(let clip):
                ClipStore.shared.refresh()
                onImported(clip)
            case .failure(let error):
                failureMessage = error.errorDescription
            }
        }
    }
}

// MARK: - Importing overlay

/// Covers a page while a video is being imported: nothing under it can be
/// touched, and a small card in the middle says "匯入中…".
struct ImportingOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.001)   // invisible, but swallows touches
                .ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text("匯入中…").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 32).padding(.vertical, 24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        }
    }
}

// MARK: - A video picked from Photos

/// What importing a video picked in the photo picker ended in.
///
/// The picker hands the video over as a file that is only promised to exist
/// while it is being handed over. So the whole import — checking the video and
/// copying it into the library — is done right there, and this carries the result.
nonisolated struct PhotoImportOutcome: Transferable {
    let result: Result<SavedClip, ClipImporter.ImportError>

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            PhotoImportOutcome(result: await ClipImporter.result(importingFrom: received.file))
        }
    }
}
