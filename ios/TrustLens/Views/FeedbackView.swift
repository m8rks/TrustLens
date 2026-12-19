import SwiftUI
import MessageUI

/// Feedback and feature requests. Sends an email from the person's own Mail app;
/// nothing is collected by the app itself.
struct FeedbackView: View {
    @State private var kind: Kind = .feedback
    @State private var message = ""
    @State private var showMail = false
    @State private var sentNote: String?

    enum Kind: String, CaseIterable, Identifiable {
        case feedback = "Feedback", feature = "Feature request", data = "Problem with the figures", bug = "Something isn\u{2019}t working"
        var id: String { rawValue }
    }

    private var email: String { AppConfig.feedbackEmail }
    private var subject: String { "Care Compass: \(kind.rawValue)" }
    private var body_: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return message + "\n\n---\nCare Compass \(v), iOS \(UIDevice.current.systemVersion)"
    }

    var body: some View {
        Form {
            Section {
                Picker("Type", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                TextField(placeholder, text: $message, axis: .vertical)
                    .lineLimit(5...12)
            } footer: {
                Text("Please don\u{2019}t include personal health information. This app can\u{2019}t give medical advice: for that, contact your GP or NHS 111.")
            }

            Section {
                if !email.isEmpty {
                    Button {
                        if MFMailComposeViewController.canSendMail() { showMail = true }
                        else if let url = mailtoURL { UIApplication.shared.open(url) }
                    } label: {
                        Label("Send by email", systemImage: "envelope.fill")
                    }
                    .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Link(destination: AppConfig.featureRequestURL) {
                    Label("Post publicly on GitHub", systemImage: "globe")
                }
            } footer: {
                Text(email.isEmpty
                     ? "Feature requests and problems can be posted on the app\u{2019}s public GitHub page (a free GitHub account is needed)."
                     : "Email opens your Mail app with the message ready to send. GitHub posts are public and need a free account.")
            }
            if let sentNote { Text(sentNote).foregroundStyle(.secondary) }
        }
        .navigationTitle("Feedback")
        .sheet(isPresented: $showMail) {
            MailView(to: email, subject: subject, body: body_) { sent in
                if sent { sentNote = "Thank you. Your message has been sent."; message = "" }
            }
            .ignoresSafeArea()
        }
    }

    private var placeholder: String {
        switch kind {
        case .feedback: "What do you like, or what could be better?"
        case .feature: "What would you like Care Compass to do?"
        case .data: "Which organisation and figure looks wrong?"
        case .bug: "What happened, and what did you expect?"
        }
    }

    private var mailtoURL: URL? {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = email
        c.queryItems = [.init(name: "subject", value: subject), .init(name: "body", value: body_)]
        return c.url
    }
}

/// The system mail composer.
struct MailView: UIViewControllerRepresentable {
    let to: String
    let subject: String
    let body: String
    let finished: (Bool) -> Void

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.setToRecipients([to])
        vc.setSubject(subject)
        vc.setMessageBody(body, isHTML: false)
        vc.mailComposeDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: MFMailComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let finished: (Bool) -> Void
        init(finished: @escaping (Bool) -> Void) { self.finished = finished }
        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            finished(result == .sent)
            controller.dismiss(animated: true)
        }
    }
}
