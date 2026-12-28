import os
import UIKit

/// Sees something through that the user wants to keep: what was just seen, a stretch of a
/// clip, a skeleton video. It goes on when its page is closed or the app is left.
@MainActor
enum Saving {
    private static let log = Logger(subsystem: "com.tiss.ReplayCam", category: "save")

    /// Does `work` until it succeeds or the user gives it up. True if it succeeded.
    /// `problem` is what the user reads if it fails, for example "這一段沒有存成功".
    ///
    /// Leaving the app or locking the phone can make it fail: iOS takes the video encoder
    /// away from an app that is not in front. Then it is simply done again when the user is
    /// back. After any other failure they are asked, on whatever page is open by then.
    ///
    /// Doing it again saves the same pictures. Pressing the button on the capture screen
    /// again would not: what was "just seen" has moved on.
    static func run(_ problem: String,
                    waitIfAway: () async -> Bool = AppPresence.waitIfAway,
                    asksToTryAgain: (_ problem: String, _ reason: String) async -> Bool = TryAgainQuestion.ask,
                    work: () async throws -> Void) async -> Bool {
        while let error = await failure(of: work) {
            log.error("\(problem): \(error.localizedDescription)")
            if await waitIfAway() { continue }
            guard await asksToTryAgain(problem, error.localizedDescription) else { return false }
        }
        return true
    }

    private static func failure(of work: () async throws -> Void) async -> Error? {
        let extraTime = BackgroundTime()
        defer { extraTime.end() }
        do { try await work(); return nil } catch { return error }
    }
}

/// "Try again?" — on top of everything, whatever is on screen.
@MainActor
private enum TryAgainQuestion {
    static func ask(_ problem: String, reason: String) async -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return false }
        // In a window of its own. A page can only show one thing at a time, and if it is
        // closed, a question it was showing disappears with it, unanswered.
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert
        // Light or dark like the app (see RootView).
        window.overrideUserInterfaceStyle = scene.keyWindow?.overrideUserInterfaceStyle ?? .unspecified
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        return await withCheckedContinuation { answer in
            let question = UIAlertController(title: problem, message: reason, preferredStyle: .alert)
            let again = UIAlertAction(title: "再試一次", style: .default) { _ in answer.resume(returning: true) }
            question.addAction(UIAlertAction(title: "不存了", style: .cancel) { _ in answer.resume(returning: false) })
            question.addAction(again)
            question.preferredAction = again
            window.rootViewController?.present(question, animated: true)
        }
    }
}

/// Asks iOS for some extra time, so that a file being written can be finished when the
/// user leaves the app or locks the phone. Makes sure it is given back exactly once.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "ReplayCam.save") { [weak self] in
            // Called on the main thread when the extra time runs out.
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
