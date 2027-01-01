import SwiftUI

struct ContentView: View {
    @Binding var incoming: IncomingImage?
    @State private var tab = Tab.translate

    private enum Tab {
        case translate, history, settings
    }

    var body: some View {
        TabView(selection: $tab) {
            TranslateView(incoming: $incoming)
                .tabItem { Label("Translate", systemImage: "text.viewfinder") }
                .tag(Tab.translate)

            HistoryView()
                .tabItem { Label("History", systemImage: "clock") }
                .tag(Tab.history)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .onChange(of: incoming) { _, image in
            if image != nil { tab = .translate }
        }
    }
}

private struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var catalog = LanguageCatalog.shared
    @AppStorage(Keys.shortcutHasRun) private var shortcutHasRun = false

    private func summary(_ codes: [String]) -> String {
        switch codes.count {
        case 0: "None"
        case 1...2: codes.map(SupportedLanguage.promptName).joined(separator: ", ")
        default: "\(codes.count) selected"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TargetLanguagePicker()
                    NavigationLink {
                        List { SourceLanguageRows() }
                            .navigationTitle("Translate from")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        LabeledContent("Translate from", value: summary(settings.snapshot().sourceLanguages))
                    }
                    NavigationLink {
                        List {
                            LanguageCheckRows(
                                languages: catalog.targets.filter { $0.code != settings.targetLanguageCode },
                                selection: $settings.understoodLanguageCodes
                            )
                        }
                        .navigationTitle("Never translate")
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        LabeledContent("Never translate", value: summary(settings.understoodLanguageCodes.filter {
                            $0 != settings.targetLanguageCode
                        }))
                    }
                    Toggle("Offer languages that are off", isOn: $settings.offersLanguages)
                } header: {
                    Text("Languages")
                } footer: {
                    Text("Use Never translate for other languages you can read. TapGloss can offer to turn a language on when it sees one that's off.")
                }

                Section("Downloads") {
                    LanguageDownloadRows()
                }

                Section {
                    NavigationLink("Set up one-press translation") { ShortcutSetupPage() }
                    // The reminder stops for good once the Shortcut has run.
                    if !shortcutHasRun {
                        Toggle("Remind me to set it up", isOn: $settings.remindsAboutShortcut)
                    }
                    Toggle("Include original screenshot", isOn: $settings.includeOriginalInResult)
                } header: {
                    Text("Shortcut")
                } footer: {
                    Text("Swipe in Quick Look to compare the translation with the original.")
                }

                Section {
                    Toggle("Save translations to History", isOn: $settings.saveHistory)
                } header: {
                    Text("History")
                } footer: {
                    Text("Keeps screenshots and translations in this app, not in Photos. Turning this off doesn't delete what's already saved.")
                }

                Section("Privacy") {
                    Text("Your screen is read and translated on this iPhone. This app doesn't send it anywhere.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Link("Privacy policy", destination: AppInfo.privacyPolicy)
                }

                Section {
                    NavigationLink("About") { AboutView() }
                }
            }
            .navigationTitle("Settings")
        }
    }
}
