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
    @StateObject private var downloads = LanguageDownloads()
    @State private var editMode = EditMode.inactive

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
                } header: {
                    Text("Translate into")
                }

                Section {
                    SourceDownloadRows(downloads: downloads, canRemove: true)
                    NavigationLink {
                        AddLanguagePage(onAdd: downloads.downloadWhenMissing)
                    } label: {
                        Text("Add Language")
                            .foregroundStyle(.tint)
                    }
                    .disabled(editMode.isEditing)
                } header: {
                    HStack {
                        Text("Translate from")
                        Spacer()
                        if !settings.snapshot().sourceLanguages.isEmpty {
                            Button(editMode.isEditing ? "Done" : "Edit") {
                                withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                            }
                            .font(.subheadline)
                        }
                    }
                } footer: {
                    Text(settings.snapshot().sourceLanguages.isEmpty
                        ? "Add the languages you see on your screen. Without any, TapGloss has to guess."
                        : "Languages you see on your screen. Each needs a download from Apple once.")
                }

                Section {
                    Toggle("Offer languages that aren't listed", isOn: $settings.offersLanguages)
                } footer: {
                    Text("When a screen is in another language, TapGloss asks if you want to add it.")
                }

                Section {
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
                } footer: {
                    Text("For other languages you can read.")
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
            .environment(\.editMode, $editMode)
            .onChange(of: settings.snapshot().sourceLanguages.isEmpty) { _, isEmpty in
                if isEmpty { editMode = .inactive }
            }
            .watchesDownloads(downloads)
            .navigationTitle("Settings")
        }
    }
}
