import MessageUI
import SwiftUI

/// Shows everything a report contains and lets the user choose where it goes.
struct ReportView: View {
    let report: ProblemReport
    private let canSendMail: Bool
    /// Tests replace Apple's email screen, which doesn't work in the simulator.
    private let testMailScreen: AnyView?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var problem = ""
    @State private var name = ""
    @FocusState private var isNaming: Bool
    @State private var attachesPictures = false
    @StateObject private var mail: MailAttempt
    @State private var mailScreenFailed = false
    @State private var showsMailTrouble = false
    @State private var showsNoMailApp = false
    @State private var saveMessage: String?
    @State private var showsPasteHint = false

    init(
        report: ProblemReport,
        canSendMail: Bool = MFMailComposeViewController.canSendMail(),
        mail: MailAttempt? = nil,
        testMailScreen: AnyView? = nil
    ) {
        self.report = report
        self.canSendMail = canSendMail
        self.testMailScreen = testMailScreen
        _mail = StateObject(wrappedValue: mail ?? MailAttempt())
    }

    private var details: String {
        report.details(
            settings: AppSettings.fromDefaults(),
            version: AppInfo.version,
            system: UIDevice.current.systemVersion,
            model: ProblemReport.deviceModel
        )
    }

    private var description: String {
        problem.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("What went wrong?") {
                    TextField("For example: the prices are missing", text: $problem, axis: .vertical)
                        .lineLimit(4...10)
                }

                Section {
                    Text(details)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                } header: {
                    Text("Also in the report")
                }

                emailSection

                Section {
                    Button("Report on GitHub", systemImage: "globe", action: openGitHub)
                } footer: {
                    Text("Opens a filled-in form on github.com. You need a GitHub account, and anyone can read your report once you submit it. Your name and pictures aren't added.")
                }
            }
            .navigationTitle("Report a Problem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            // Not on the email section: a sheet on a section with a footer is
            // presented twice, and closes by itself.
            .sheet(isPresented: $mail.isOpen, onDismiss: mailClosed) {
                if let testMailScreen {
                    testMailScreen
                } else {
                    MailView(
                        address: AppInfo.supportEmail,
                        subject: subject,
                        message: emailBody,
                        pictures: pictures,
                        onFinish: mail.finish
                    )
                    .ignoresSafeArea()
                }
            }
            .alert("Apple's email screen closed by itself", isPresented: $showsMailTrouble) {
                Button("Open Mail App", action: openMailApp)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your report may not have been sent. You can send it from your mail app instead. To add the pictures, save them first.")
            }
            .alert("No mail app found", isPresented: $showsNoMailApp) {
                Button("Copy Report") {
                    UIPasteboard.general.string = "\(AppInfo.supportEmail)\n\n\(subject)\n\n\(emailBody)"
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You can copy the report and send it to \(AppInfo.supportEmail) yourself.")
            }
            .alert(saveMessage ?? "", isPresented: Binding(
                get: { saveMessage != nil },
                set: { if !$0 { saveMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            }
            .alert("Paste your description", isPresented: $showsPasteHint) {
                Button("Open GitHub") { openURL(ReportLink.gitHub(description: description, details: details).url) }
            } message: {
                Text("It's too long to fill in for you, so it has been copied. Paste it into the form.")
            }
        }
    }

    /// Apple lets an app leave a feedback form out of its privacy label only if
    /// the form shows the sender's name next to everything else that is sent.
    /// That is why email needs a name.
    private var emailSection: some View {
        Section {
            LabeledContent("Your name") {
                TextField("Name or nickname", text: $name)
                    .focused($isNaming)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .multilineTextAlignment(.trailing)
            }
            if canAttach {
                Toggle("Attach the pictures", isOn: $attachesPictures)
                if attachesPictures {
                    HStack(spacing: 12) {
                        ForEach(Array([report.original, report.translated].compactMap { $0 }.enumerated()), id: \.offset) { _, image in
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 180)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("The original and translated pictures")
                }
            }
            Button("Email the Developer", systemImage: "envelope", action: sendEmail)
            if report.hasPictures, !canAttach {
                Button("Save the Pictures", systemImage: "square.and.arrow.down") {
                    Task { await savePictures() }
                }
            }
        } footer: {
            Text("Only the developer gets the report, your name and your email address. Enter a name to send it. \(emailHint)")
        }
    }

    private var emailHint: String {
        if report.hasPictures, !canAttach {
            return String(localized: "Opens your mail app. To add the pictures, save them to Photos first and attach them there.")
        }
        return canAttach && attachesPictures
            ? String(localized: "Uses Apple's Mail, which can attach the pictures.")
            : String(localized: "Opens your mail app.")
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A link to a mail app can't carry pictures. Apple's email screen can, but
    /// only uses accounts from Apple's Mail.
    private var canAttach: Bool { report.hasPictures && canSendMail && !mailScreenFailed }

    private var subject: String { "TapGloss problem (\(AppInfo.version))" } // Not translated
    private var emailBody: String {
        ReportLink.emailBody(name: trimmedName, description: description, details: details)
    }

    private var pictures: [(name: String, data: Data)] {
        [("original.png", report.original), ("translated.png", report.translated)].compactMap { name, image in
            image?.pngData().map { (name, $0) }
        }
    }

    private func sendEmail() {
        if trimmedName.isEmpty {
            isNaming = true
        } else if canAttach, attachesPictures {
            mail.open()
        } else {
            openMailApp()
        }
    }

    /// Opens the mail app the user chose in iOS Settings, such as Gmail.
    private func openMailApp() {
        guard let link = ReportLink.email(to: AppInfo.supportEmail, subject: subject, body: emailBody) else {
            showsNoMailApp = true
            return
        }
        openURL(link) { opened in if !opened { showsNoMailApp = true } }
    }

    private func savePictures() async {
        var message: String?
        for image in [report.original, report.translated].compactMap({ $0 }) {
            message = await PhotoSaver.save(image)
        }
        saveMessage = message
    }

    private func mailClosed() {
        switch mail.outcome() {
        case .sent: dismiss()
        case .cancelled: break
        case .failed:
            mailScreenFailed = true
            showsMailTrouble = true
        }
    }

    private func openGitHub() {
        let link = ReportLink.gitHub(description: description, details: details)
        if link.isCut {
            UIPasteboard.general.string = description
            showsPasteHint = true
        } else {
            openURL(link.url)
        }
    }
}

/// One use of Apple's email screen, to notice when it closes without the user.
@MainActor
final class MailAttempt: ObservableObject {
    enum Outcome { case sent, cancelled, failed }

    /// Nobody sends or cancels an email this fast.
    static let shortest: TimeInterval = 1.5

    @Published var isOpen = false
    private var openedAt = Date.distantPast
    private var result: MFMailComposeResult?

    func open(now: Date = Date()) {
        openedAt = now
        result = nil
        isOpen = true
    }

    /// What Apple's screen reports. It can also close without reporting.
    func finish(_ result: MFMailComposeResult) {
        self.result = result
        isOpen = false
    }

    func outcome(now: Date = Date()) -> Outcome {
        if result == .failed || now.timeIntervalSince(openedAt) < Self.shortest { return .failed }
        return result == .sent ? .sent : .cancelled
    }
}

/// Apple's email screen, where the user can still change everything.
private struct MailView: UIViewControllerRepresentable {
    let address: String
    let subject: String
    let message: String
    let pictures: [(name: String, data: Data)]
    let onFinish: (MFMailComposeResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = context.coordinator
        mail.setToRecipients([address])
        mail.setSubject(subject)
        mail.setMessageBody(message, isHTML: false)
        for picture in pictures {
            mail.addAttachmentData(picture.data, mimeType: "image/png", fileName: picture.name)
        }
        return mail
    }

    func updateUIViewController(_ mail: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (MFMailComposeResult) -> Void

        init(onFinish: @escaping (MFMailComposeResult) -> Void) { self.onFinish = onFinish }

        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: Error?
        ) {
            onFinish(error == nil ? result : .failed)
        }
    }
}
