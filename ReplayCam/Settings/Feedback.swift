import Foundation

/// What somebody wants to tell the people who make the app, as a mail. No UI.
///
/// The app itself sends nothing and does not use the network: the mail is sent by the user,
/// from their own mail app, after they have seen everything that is in it.
nonisolated struct Feedback: Identifiable {
    /// Who gets the mails. Empty: not decided yet, the mail then opens without a receiver.
    ///
    /// Everybody who has the app can read this address, and so can everybody who looks at the
    /// code, which is public. Apps that are already installed go on using it. So this should be
    /// a shared mailbox, not the address of one person.
    static let address = ""

    enum Topic: String, CaseIterable, Identifiable {
        case capture, replay, library, analysis, wish, other

        var id: Self { self }

        var name: String {
            switch self {
            case .capture:  return "拍攝和延遲畫面"
            case .replay:   return "回放和儲存"
            case .library:  return "片段庫和播放"
            case .analysis: return "骨架分析"
            case .wish:     return "想要的新功能"
            case .other:    return "其他"
            }
        }
    }

    let id = UUID()
    let topic: Topic
    let text: String
    /// About the app and the device (see `FeedbackFacts`); nil if they are not to be sent.
    let facts: String?

    /// Nobody has to read an empty mail.
    static func isWorthSending(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var subject: String { "ReplayCam 問題回饋：\(topic.name)" }

    var body: String {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let facts else { return words }
        return "\(words)\n\n──────────\n以下由 ReplayCam 自動附上，用來找出問題，不想附上的可以刪掉。\n\(facts)"
    }

    /// Opens the mail in whatever app the user writes mails with.
    var link: URL? {
        // Lines end with CR LF in such links (RFC 6068).
        let lines = body.replacingOccurrences(of: "\n", with: "\r\n")
        return URL(string: "mailto:\(Self.escaped(Self.address, alsoAllowed: "@"))?subject=\(Self.escaped(subject))&body=\(Self.escaped(lines))")
    }

    /// Everything in one text, to be sent some other way.
    var plainText: String {
        (Self.address.isEmpty ? "" : "寄給：\(Self.address)\n") + "\(subject)\n\n\(body)"
    }

    /// Leaves only what means nothing special in a link. Not `CharacterSet.urlQueryAllowed`: with
    /// that, "&" would end the text, and some mail apps would turn "+" into a space.
    private static func escaped(_ text: String, alsoAllowed: String = "") -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~" + alsoAllowed)
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }
}

/// What helps to find a problem nobody can see here: versions, the kind of device, the settings,
/// and how the latest recordings went. No pictures, no names of clips or folders.
nonisolated struct FeedbackFacts {
    let app: String
    let device: String
    let system: String
    let capture: String
    let library: Library

    var text: String {
        var lines = ["App：\(app)", "裝置：\(device)", "系統：\(system)", "拍攝設定：\(capture)",
                     "片段：\(library.count) 個" + (library.imported > 0 ? "（匯入 \(library.imported) 個）" : "")
                     + "，\(library.bytes.formatted(.byteCount(style: .file)))"]
        if !library.recordings.isEmpty { lines += ["最近錄的片段："] + library.recordings }
        return lines.joined(separator: "\n")
    }

    struct Library {
        var count = 0
        var imported = 0
        var bytes: Int64 = 0
        /// One line for each of the latest recordings, newest first.
        var recordings: [String] = []

        /// Looks at the clips in `directory`, and reads what the latest ones say about how
        /// they were recorded.
        @concurrent static func read(from directory: URL = ClipStore.clipsDirectory, recordings limit: Int = 3) async -> Library {
            let clips = ClipStore.listClips(in: directory)
            var library = Library(count: clips.count, imported: clips.count(where: \.isImported),
                                  bytes: await ClipStore.bytesUsed(in: directory))
            for clip in clips.lazy.filter({ !$0.isImported }).prefix(limit) {
                let record = await ClipMetadata.read(from: clip.url)
                library.recordings.append("\(day.string(from: clip.date))　\(record.map(words(for:)) ?? "沒有錄製紀錄")")
            }
            return library
        }

        /// The record inside a clip (see `ClipMetadata`) in words.
        static func words(for record: String) -> String {
            let fields = ClipMetadata.fields(of: record)
            guard let fps = fields["fps"], let source = fields["source"], let output = fields["output"], let held = fields["held"] else {
                return record
            }
            return "\(fps) fps，相機送來 \(source) 張，影片 \(output) 張（補了 \(held) 張）"
                + (fields["capture"].map { "，\($0)" } ?? "") + (fields["trim"] == nil ? "" : "，另存的一段")
        }

        private static let day: DateFormatter = {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "M/d HH:mm"
            return format
        }()
    }

    /// How the capture screen is set up.
    static func captureSettings(in defaults: UserDefaults = .standard) -> String {
        func saved<Value>(_ key: String, _ usual: Value) -> Value { defaults.object(forKey: key) as? Value ?? usual }
        let isFront = saved(AppSettings.Key.defaultCamera, AppSettings.defaultCamera) == AppSettings.Camera.front
        return "\(saved(AppSettings.Key.recordingFPS, AppSettings.defaultRecordingFPS)) fps、"
            + "延遲 \(Int(saved(AppSettings.Key.defaultDelay, AppSettings.defaultDelay))) 秒、"
            + "\(isFront ? "前" : "後")鏡頭、儲存剛才 \(Int(saved(AppSettings.Key.quickSaveSeconds, AppSettings.quickSaveSeconds))) 秒"
    }

    /// The device as Apple numbers it, for example "iPhone17,4".
    static var deviceModel: String {
        #if targetEnvironment(simulator)
        return "模擬器 " + (ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "")
        #else
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        #endif
    }
}

extension Bundle {
    /// Version and build of the app, for example "2.0（1）".
    nonisolated var version: String {
        "\(infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")（\(infoDictionary?["CFBundleVersion"] as? String ?? "-")）"
    }
}
