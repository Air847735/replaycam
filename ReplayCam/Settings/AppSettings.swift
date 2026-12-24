import Foundation

/// The user's saved preferences: the UserDefaults keys and their default values
/// in one place, so the capture screen and the settings screen cannot drift apart.
///
/// The key strings and the stored values ("back" / "front") are part of the
/// user's saved data. Do not rename them: an update would lose the user's settings.
nonisolated enum AppSettings {

    enum Key {
        static let defaultDelay  = "defaultDelay"
        static let recordingFPS  = "recordingFPS"
        static let defaultCamera = "defaultCamera"
        static let quickSaveSeconds = "quickSaveSeconds"
        /// A `ReadingChoice`. Its default is `ReadingChoice.standard`.
        static let shownReadings = "shownReadings"
    }

    /// Delay shown when the capture screen opens, in seconds.
    static let defaultDelay: Double = 3.0
    /// Capture frame rate.
    static let defaultRecordingFPS: Int = 30
    /// Which camera the capture screen opens with.
    static let defaultCamera: String = Camera.back
    /// Length of the clip the quick save on the capture screen makes, in seconds.
    static let quickSaveSeconds: Double = 10

    /// Stored values for `Key.defaultCamera`.
    enum Camera {
        static let back  = "back"
        static let front = "front"
    }
}
