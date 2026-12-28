import Foundation

/// What a button that saves a clip looks like and whether it can be pressed.
nonisolated enum SaveButtonState: Equatable {
    /// Not enough frames in the buffer yet.
    case preparing
    case ready
    /// A clip is being written.
    case saving
    /// A clip has just been written. The button says so for a moment and can already
    /// be used again.
    case saved

    /// How long the app says that something was saved, in seconds.
    static let savedNoticeSeconds: Double = 2.5

    /// The button's text; `action` is what it says when it is ready.
    func title(action: String) -> String {
        switch self {
        case .preparing: return "準備中"
        case .ready:     return action
        case .saving:    return "儲存中"
        case .saved:     return "已存到片段庫"
        }
    }

    var isEnabled: Bool { self == .ready || self == .saved }
}
