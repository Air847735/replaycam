import SafariServices
import SwiftUI

/// Settings → 問題回饋: opens the form for telling the people who make the app what went wrong
/// or what is missing (see `Feedback`).
struct FeedbackPage: View {
    @State private var addsFacts = true
    /// The form, while it is open.
    @State private var form: Form?

    private struct Form: Identifiable {
        let id: URL
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("遇到問題，或想要新功能，都可以告訴我們。")
                    .padding(.horizontal, Self.inset)
                factsRow
                openButton
            }
            .frame(maxWidth: 640)
            .padding(Theme.pageMargin)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.page.ignoresSafeArea())
        .navigationTitle("問題回饋")
        .pageNavigationBar()
        // Not a sheet: pulled down by accident, it would take along what has been written.
        .fullScreenCover(item: $form) { form in
            WebPage(link: form.id) { self.form = nil }.ignoresSafeArea()
        }
    }

    private var factsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("附上裝置資料", isOn: $addsFacts)
                .tint(Theme.tint)
                .padding(.horizontal, Self.inset).padding(.vertical, 8)
                .frame(minHeight: 52)
                .pageCard()
            Text("能更快找到原因。會先填在表單裡，送出前看得到，也可以修改或刪掉。\n包含 App 和系統的版本、裝置型號、拍攝設定、片段的數量和占用空間，以及最近 3 支錄製片段的時間、幀率、張數和畫面大小。不含影片內容和片段名稱。")
                .noteStyle().padding(.horizontal, Self.inset)
        }
    }

    private var openButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: open) { WideButtonLabel(title: "填寫表單", icon: "square.and.pencil", isStacked: false) }
                .buttonStyle(WideButtonStyle(kind: .main))
            // What is in the link has reached Google when the page opens, not when the form is sent.
            Text("需要網路，會打開 Google 表單。附上的裝置資料在打開時就會傳到 Google，您填的內容送出後也會存在那裡，由國家運動科學中心用來改進 ReplayCam。")
                .noteStyle().padding(.horizontal, Self.inset)
        }
    }

    private static let inset: CGFloat = 16

    private func open() {
        Task {
            let facts = addsFacts ? await currentFacts().text : nil
            // Tapped twice: the form is open already.
            if form == nil { form = Feedback.link(facts: facts).map(Form.init) }
        }
    }

    private func currentFacts() async -> FeedbackFacts {
        FeedbackFacts(app: Bundle.main.version, device: FeedbackFacts.deviceModel,
                      system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
                      capture: FeedbackFacts.captureSettings(), library: await .read())
    }
}

/// A page of the web inside the app. The system loads and shows it, on its own: the app cannot
/// see what is written there, and the page is not stopped by `OfflineGuard`.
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
