import AVFoundation

/// What a clip's file says about how it was recorded, so that any clip can be checked
/// later. MP4 files keep only a few standard metadata fields — custom ones are silently
/// dropped when the file is written — so everything goes into the description as
/// `ReplayCam key=value key=value …`.
nonisolated enum ClipMetadata {
    static let marker = "ReplayCam"

    /// `description` in the form a writer or an export takes it.
    static func item(description: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = .commonIdentifierDescription
        item.value = description as NSString
        item.extendedLanguageTag = "und"
        return item
    }

    /// The raw description of a clip, or nil if it was not written by this app.
    static func read(from url: URL) async -> String? {
        let asset = AVURLAsset(url: url)
        guard let formats = try? await asset.load(.availableMetadataFormats) else { return nil }
        for format in formats {
            for item in (try? await asset.loadMetadata(for: format)) ?? [] {
                if let text = try? await item.load(.stringValue), text.hasPrefix(marker) { return text }
            }
        }
        return nil
    }

    /// Splits a description into its `key=value` fields.
    static func fields(of description: String) -> [String: String] {
        var result: [String: String] = [:]
        for token in description.split(separator: " ") {
            guard let eq = token.firstIndex(of: "=") else { continue }
            result[String(token[..<eq])] = String(token[token.index(after: eq)...])
        }
        return result
    }
}
