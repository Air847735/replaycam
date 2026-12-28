import SafariServices
import SwiftUI

/// A page of the web that can be opened inside the app.
struct WebLink: Identifiable {
    let id: URL

    /// The privacy policy on the website of the centre; `docs/privacy-policy.html` is what it
    /// should say. Apps that are already installed go on using this link, so the page has to stay
    /// at this address.
    static let privacyPolicy = WebLink(id: URL(string: "https://stcm.tiss.org.tw/privacy-policy.html")!)
}

extension View {
    /// Shows a page of the web until the user closes it.
    ///
    /// Not a sheet: pulled down by accident, it would take along what has been written there.
    func webPage(_ link: Binding<WebLink?>) -> some View {
        fullScreenCover(item: link) { shown in
            WebPage(link: shown.id) { link.wrappedValue = nil }.ignoresSafeArea()
        }
    }
}

/// The system loads and shows the page, on its own: the app cannot see what is written there, and
/// the page is not stopped by `OfflineGuard`.
private struct WebPage: UIViewControllerRepresentable {
    let link: URL
    let closed: () -> Void

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let page = SFSafariViewController(url: link)
        page.delegate = context.coordinator
        return page
    }

    func updateUIViewController(_ page: SFSafariViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(closed: closed) }

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        private let closed: () -> Void

        init(closed: @escaping () -> Void) { self.closed = closed }

        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { closed() }
    }
}
