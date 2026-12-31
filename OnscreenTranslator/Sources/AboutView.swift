import SwiftUI

enum AppInfo {
    static let source = URL(string: "https://github.com/laz-/unforeign")!
    static let privacyPolicy = URL(string: "https://github.com/laz-/unforeign/blob/main/PRIVACY.md")!
    static let support = URL(string: "https://github.com/laz-/unforeign/blob/main/SUPPORT.md")!
    static let original = URL(string: "https://github.com/yeshengliu/OnscreenTranslator")!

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
    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: AppInfo.version)
            } footer: {
                Text("Unforeign is free and open source.")
            }

            Section {
                Link("Privacy policy", destination: AppInfo.privacyPolicy)
                Link("Support", destination: AppInfo.support)
                Link("Source code", destination: AppInfo.source)
            }

            Section {
                Link("OnscreenTranslator", destination: AppInfo.original)
                NavigationLink("License") { LicenseView() }
            } header: {
                Text("Credits")
            } footer: {
                Text("Unforeign is derived from OnscreenTranslator by Yesheng Liu.")
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicenseView: View {
    var body: some View {
        ScrollView {
            Text(AppInfo.license ?? "MIT License. The full text is in the source code.")
                .font(.footnote)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("License")
        .navigationBarTitleDisplayMode(.inline)
    }
}
