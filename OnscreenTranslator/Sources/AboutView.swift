import SwiftUI

enum AppInfo {
    static let source = URL(string: "https://github.com/laz-/tapgloss")!
    static let privacyPolicy = URL(string: "https://github.com/laz-/tapgloss/blob/main/PRIVACY.md")!
    static let support = URL(string: "https://github.com/laz-/tapgloss/blob/main/SUPPORT.md")!
    /// Where private reports go. Also in SUPPORT.md and PRIVACY.md.
    static let supportEmail = "tapgloss.official@gmail.com" // Not translated
    static let original = URL(string: "https://github.com/yeshengliu/OnscreenTranslator")!

    /// The date and the build number, such as "270115 (97)". See scripts/app-version.
    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// The repository's LICENSE file, bundled with the app.
    static var license: String? {
        Bundle.main.url(forResource: "LICENSE", withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
}

struct AboutView: View {
    @State private var report: ProblemReport?

    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: AppInfo.version)
            } footer: {
                Text("A free, open source screen translator. It turns a screenshot into a translated image with the same layout.")
            }

            Section {
                Link("Privacy policy", destination: AppInfo.privacyPolicy)
                Link("Support", destination: AppInfo.support)
                Button("Report a Problem") { report = ProblemReport() }
                    .accessibilityIdentifier("reportProblem")
                Link("Source code", destination: AppInfo.source)
            }

            Section {
                Link("OnscreenTranslator", destination: AppInfo.original)
                NavigationLink("License") { LicenseView() }
            } header: {
                Text("Credits")
            } footer: {
                Text("TapGloss is derived from OnscreenTranslator by Yesheng Liu.")
            }
        }
        .sheet(item: $report) { ReportView(report: $0) }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicenseView: View {
    var body: some View {
        ScrollView {
            Text(AppInfo.license ?? String(localized: "MIT License. The full text is in the source code."))
                .font(.footnote)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("License")
        .navigationBarTitleDisplayMode(.inline)
    }
}
