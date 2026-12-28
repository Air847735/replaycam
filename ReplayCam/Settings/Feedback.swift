import Foundation

/// The form in which people tell those who make the app what went wrong or what is missing.
/// No UI.
///
/// It is a page of Google Forms, which the system shows inside the app (see `FeedbackPage`).
/// The app itself does not use the network. What it knows about the device is in the link, so
/// the page opens with that question already answered, and Google has it from then on.
nonisolated enum Feedback {
    /// The form for those who fill it in. Its words can be changed on Google without a new version
    /// of the app; `docs/feedback-form` has all of them.
    ///
    /// Apps that are already installed go on using this link, so the form must not be deleted.
    static let form = "https://docs.google.com/forms/d/e/1FAIpQLSeJssMcYmbMZRGZ1bw7KUHh2ZWf1UtKqqN5I42K9Ow6fTIaRg/viewform"

    /// The question 裝置資料 in that form. Its number stays the same when the words are changed;
    /// a question that is deleted and made again has another one.
    static let factsQuestion = "entry.1575456384"

    /// Opens the form.
    /// - Parameter facts: About the app and the device (see `FeedbackFacts`); nil if they are not
    ///   to be sent.
    static func link(facts: String?) -> URL? {
        // Google's own words around the questions in the language of the app, not of the phone.
        let link = "\(form)?usp=pp_url&hl=zh-TW"
        return URL(string: facts.map { "\(link)&\(factsQuestion)=\(escaped($0))" } ?? link)
    }

    /// Leaves only what means nothing special in a link. Not `CharacterSet.urlQueryAllowed`: with
    /// that, "&" would end the text and "+" would become a space.
    private static func escaped(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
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
