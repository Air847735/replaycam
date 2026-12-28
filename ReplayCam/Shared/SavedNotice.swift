import SwiftUI

/// Says for a moment that something was saved, where no button of its own can say it.
///
/// It is put on the window, on top of whatever page is open by then: a save goes on when the
/// page it was started from is closed.
@MainActor
enum SavedNotice {
    private static weak var current: UIView?

    /// Somebody who has left the app reads it when they are back.
    static func show(_ text: String) async {
        _ = await AppPresence.waitIfAway()
        guard let window = AppPresence.frontScene?.keyWindow else { return }
        current?.removeFromSuperview()

        let notice = UIHostingConfiguration { SavedNoticeLabel(text: text) }.margins(.all, 0).makeContentView()
        // A tap goes to what is under it.
        notice.isUserInteractionEnabled = false
        notice.alpha = 0
        notice.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(notice)
        // Above the buttons at the bottom of the player and the library.
        let area = window.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            notice.centerXAnchor.constraint(equalTo: area.centerXAnchor),
            notice.widthAnchor.constraint(lessThanOrEqualTo: area.widthAnchor, constant: -2 * Theme.pageMargin),
            notice.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -72),
        ])
        current = notice

        UIView.animate(withDuration: 0.25) { notice.alpha = 1 }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        // In turn: VoiceOver may just be reading the page that has come back.
        UIAccessibility.post(notification: .announcement, argument: NSAttributedString(
            string: text, attributes: [.accessibilitySpeechQueueAnnouncement: true]))

        try? await Task.sleep(for: .seconds(SaveButtonState.savedNoticeSeconds))
        UIView.animate(withDuration: 0.25) { notice.alpha = 0 } completion: { _ in notice.removeFromSuperview() }
    }
}

/// The same on light, dark and black pages.
private struct SavedNoticeLabel: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "checkmark")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20).frame(minHeight: 44)
            .background(Theme.navy, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.22)))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
            .fixedSize()
    }
}
