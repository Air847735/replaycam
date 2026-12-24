import MessageUI
import SwiftUI

/// Settings → 問題回饋: tells the people who make the app what went wrong or what is missing.
/// It becomes a mail, which the user looks at and sends (see `Feedback`).
struct FeedbackPage: View {
    /// Kept until the mail has been sent, so that nobody has to write it twice.
    @AppStorage("feedbackDraft") private var text = ""
    @AppStorage("feedbackTopic") private var topic = Feedback.Topic.other
    @State private var addsFacts = true
    @State private var library = FeedbackFacts.Library()

    /// The mail in the system's mail page.
    @State private var mail: Feedback?
    @State private var outcome = MFMailComposeResult.cancelled
    /// The same words, to be sent some other way.
    @State private var isSharing = false
    @State private var isInMailApp = false
    @State private var question: Question?

    @FocusState private var isWriting: Bool
    @ScaledMetric private var lineHeight = 22.0
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { geo in
            ScrollViewReader { page in
                // Not a `List` like the settings: it does not make a row smaller when the
                // keyboard gets taller, and then one writes behind the keyboard.
                ScrollView {
                    VStack(spacing: 28) {
                        topicRow
                        words(room: geo.size.height)
                        factsRow
                        sendButton
                    }
                    .frame(maxWidth: 640)
                    .padding(Theme.pageMargin)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                // The room above the keyboard changes when it opens and when the device is turned.
                .onChange(of: isWriting ? geo.size.height : 0) { _, room in
                    if room > 0 { withAnimation { page.scrollTo("text", anchor: .center) } }
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.page.ignoresSafeArea())
        .navigationTitle("問題回饋")
        .pageNavigationBar()
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { isWriting = false }
            }
        }
        .task { library = await FeedbackFacts.Library.read() }
        .sheet(item: $mail) {
            // Only now: nothing can be shown while the mail page is still closing.
            if outcome == .sent { question = .thanks }
            if outcome == .failed { question = .cannotMail }
        } content: { mail in
            MailPage(mail: mail) { outcome = $0; self.mail = nil }.ignoresSafeArea()
        }
        .sheet(isPresented: $isSharing) { ShareSheet(items: [feedback.plainText]) }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, isInMailApp else { return }
            isInMailApp = false
            question = .wasItSent
        }
        .alert(question?.title ?? "", isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
               presenting: question) { question in
            switch question {
            case .thanks:
                Button("好", action: finish)
            case .wasItSent:
                Button("寄出了", action: finish)
                Button("用其他方式傳送") { isSharing = true }
                Button("還沒", role: .cancel) {}
            case .cannotMail:
                Button("用其他方式傳送") { isSharing = true }
                Button("取消", role: .cancel) {}
            }
        } message: { question in
            Text(question.message)
        }
    }

    // MARK: - The parts of the page

    private var topicRow: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return Menu {
            Picker("這是關於", selection: $topic) {
                ForEach(Feedback.Topic.allCases) { Text($0.name).tag($0) }
            }
        } label: {
            layout {
                Text("這是關於").foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    Text(topic.name)
                    Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold))
                }
                .foregroundStyle(Theme.tint)
                .frame(maxWidth: textSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, Self.inset).padding(.vertical, 8)
            .frame(minHeight: Self.rowHeight)
            .pageCard()
        }
        .accessibilityLabel("這是關於")
        .accessibilityValue(topic.name)
    }

    /// - Parameter room: The height of the page above the keyboard. The field fits into it and
    ///   scrolls its own text, so that one sees what one writes in landscape too.
    private func words(room: CGFloat) -> some View {
        let question = topic == .wish ? "想要什麼功能？" : "發生了什麼事？"
        let example = topic == .wish ? "例如：想做到什麼、會在什麼時候用。" : "例如：做了什麼、看到什麼、是不是每次都這樣。"
        let margins = EdgeInsets(top: 8, leading: 5, bottom: 8, trailing: 5)   // around the text of every `TextEditor`
        let lines = (room - 32).clamped(to: lineHeight...lineHeight * 8)
        return VStack(alignment: .leading, spacing: 10) {
            Text(question).font(.headline).padding(.horizontal, Self.inset).accessibilityHidden(true)
            TextEditor(text: $text)
                .focused($isWriting)
                .scrollContentBackground(.hidden)
                .frame(height: lines + margins.top + margins.bottom)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(example).foregroundStyle(Theme.inkSoft).padding(margins).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .accessibilityLabel(question)
                .accessibilityHint(example)
                .padding(.vertical, 8).padding(.horizontal, Self.inset - margins.leading)
                .pageCard()
                .id("text")
        }
    }

    private var factsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("附上裝置資料", isOn: $addsFacts)
                .tint(Theme.tint)
                .padding(.horizontal, Self.inset).padding(.vertical, 8)
                .frame(minHeight: Self.rowHeight)
                .pageCard()
            Text("能更快找到原因。包含 App 和系統的版本、裝置型號、拍攝設定、片段的數量和占用空間，以及最近 3 支錄製片段的時間、幀率和張數。不含影片內容。")
                .noteStyle().padding(.horizontal, Self.inset)
        }
    }

    private var sendButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: send) { WideButtonLabel(title: "用郵件寄出", icon: "envelope", isStacked: false) }
                .buttonStyle(WideButtonStyle(kind: .main))
                .disabled(!Feedback.isWorthSending(text))
            Text("會先打開郵件讓你確認，寄出前都可以修改，也可以加上截圖或影片。ReplayCam 自己不會傳送任何資料。")
                .noteStyle().padding(.horizontal, Self.inset)
        }
    }

    private static let inset: CGFloat = 16
    private static let rowHeight: CGFloat = 52

    // MARK: - Sending

    private var feedback: Feedback {
        let facts = FeedbackFacts(app: Bundle.main.version, device: FeedbackFacts.deviceModel,
                                  system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
                                  capture: FeedbackFacts.captureSettings(), library: library)
        return Feedback(topic: topic, text: text, facts: addsFacts ? facts.text : nil)
    }

    /// In this app if the Mail app has an account; otherwise in the mail app the user has chosen.
    private func send() {
        isWriting = false
        if MFMailComposeViewController.canSendMail() {
            outcome = .cancelled
            mail = feedback
        } else if let link = feedback.link {
            // Said before leaving: the answer may only arrive when the user is back.
            isInMailApp = true
            openURL(link) { isOpen in
                guard !isOpen else { return }
                isInMailApp = false
                question = .cannotMail
            }
        }
    }

    private func finish() {
        text = ""
        topic = .other
        dismiss()
    }

    private enum Question {
        case thanks, wasItSent, cannotMail

        var title: String {
            switch self {
            case .thanks:     return "謝謝你的回饋"
            case .wasItSent:  return "郵件寄出了嗎？"
            case .cannotMail: return "郵件沒有寄出"
            }
        }

        var message: String {
            switch self {
            case .thanks:     return "已經交給「郵件」寄出。"
            case .wasItSent:  return "還沒寄出的話，內容會留在這裡。"
            case .cannotMail: return "這台裝置可能沒有設定郵件帳號。內容會留在這裡，也可以用其他方式傳送。"
            }
        }
    }
}

/// The system's page for a new mail, already filled in.
private struct MailPage: UIViewControllerRepresentable {
    let mail: Feedback
    let finished: (MFMailComposeResult) -> Void

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let page = MFMailComposeViewController()
        page.mailComposeDelegate = context.coordinator
        if !Feedback.address.isEmpty { page.setToRecipients([Feedback.address]) }
        page.setSubject(mail.subject)
        page.setMessageBody(mail.body, isHTML: false)
        return page
    }

    func updateUIViewController(_ page: MFMailComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let finished: (MFMailComposeResult) -> Void

        init(finished: @escaping (MFMailComposeResult) -> Void) { self.finished = finished }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            finished(result)
        }
    }
}
