import MessageUI
import SwiftUI

/// Shows everything a report contains and lets the user choose where it goes.
struct ReportView: View {
    let report: ProblemReport
    var canSendMail = MFMailComposeViewController.canSendMail()

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var problem = ""
    @State private var attachesPictures = false
    @State private var showsMail = false
    @State private var showsNoMailApp = false
    @State private var showsPasteHint = false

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
                    Text("Opens a filled-in form on github.com. You need a GitHub account, and anyone can read your report once you submit it. Pictures aren't added.")
                }
            }
            .navigationTitle("Report a Problem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .alert("Paste your description", isPresented: $showsPasteHint) {
                Button("Open GitHub") { openURL(ReportLink.gitHub(description: description, details: details).url) }
            } message: {
                Text("It's too long to fill in for you, so it has been copied. Paste it into the form.")
            }
        }
    }

    private var emailSection: some View {
        Section {
            if report.hasPictures, canSendMail {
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
            Button("Email the Developer", systemImage: "envelope") { sendEmail() }
        } footer: {
            Text(report.hasPictures && !canSendMail
                 ? "Only the developer gets it. You can add the picture in your mail app."
                 : "Only the developer gets it.")
        }
        .sheet(isPresented: $showsMail) {
            MailView(address: AppInfo.supportEmail, subject: subject, message: emailBody, pictures: attachesPictures ? pictures : []) { sent in
                showsMail = false
                if sent { dismiss() }
            }
            .ignoresSafeArea()
        }
        .alert("No mail app found", isPresented: $showsNoMailApp) {
            Button("Copy Address") { UIPasteboard.general.string = AppInfo.supportEmail }
            Button("OK", role: .cancel) {}
        } message: {
            Text("You can write to \(AppInfo.supportEmail).")
        }
    }

    private var subject: String { "TapGloss problem (\(AppInfo.version))" }
    private var emailBody: String { "\(description)\n\n\(details)" }

    private var pictures: [(name: String, data: Data)] {
        [("original.png", report.original), ("translated.png", report.translated)].compactMap { name, image in
            image?.pngData().map { (name, $0) }
        }
    }

    private func sendEmail() {
        if canSendMail {
            showsMail = true
        } else if let url = ReportLink.email(to: AppInfo.supportEmail, subject: subject, body: emailBody) {
            openURL(url) { opened in if !opened { showsNoMailApp = true } }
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

/// Apple's email screen, where the user can still change everything.
private struct MailView: UIViewControllerRepresentable {
    let address: String
    let subject: String
    let message: String
    let pictures: [(name: String, data: Data)]
    let onFinish: (_ sent: Bool) -> Void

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
        let onFinish: (Bool) -> Void

        init(onFinish: @escaping (Bool) -> Void) { self.onFinish = onFinish }

        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: Error?
        ) {
            onFinish(result == .sent)
        }
    }
}
