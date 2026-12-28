import SwiftUI

/// Whether the app is on screen, for work iOS does not allow while it is not — reading
/// pictures out of a video, above all — and for what the user should not miss.
@MainActor
enum AppPresence {
    /// Waits until the app is in front again. True if it was not.
    ///
    /// Anything but "active" counts as away: while the phone is being locked the app is
    /// "inactive" for a moment first, and the decoder can already be gone by then.
    static func waitIfAway() async -> Bool {
        guard UIApplication.shared.applicationState != .active else { return false }
        let returns = NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification).map { _ in () }
        for await _ in returns { break }
        return true
    }

    /// Where to show something that is not part of a page.
    static var frontScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}

extension View {
    /// Keeps the phone from locking itself while `isBusy`: nobody touches it during work
    /// that takes a while, and the lock would interrupt that work.
    func keepsScreenOn(while isBusy: Bool) -> some View {
        self
            .onChange(of: isBusy, initial: true) { _, isBusy in UIApplication.shared.isIdleTimerDisabled = isBusy }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
