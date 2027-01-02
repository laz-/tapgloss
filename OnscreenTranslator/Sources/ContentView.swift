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
    @ObservedObject private var downloads = LanguageDownloads.shared
    @State private var editMode = EditMode.inactive

    /// Without variants, because a text doesn't show which one it is.
    private var plainLanguages: [AppleLanguage] {
        let codes = Set(catalog.targets.map(\.code)).subtracting([AppleLanguage.code(for: settings.target)])
        return SupportedLanguage.all.filter { codes.contains($0.code) }.map { AppleLanguage(id: $0.code) }
    }

    private func summary(_ codes: [String]) -> String {
        switch codes.count {
        case 0: String(localized: "None")
        case 1...2: codes.map(AppleLanguage.name).joined(separator: ", ")
        default: String(localized: "\(codes.count) selected")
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
                    SourceDownloadRows(canRemove: true)
                    NavigationLink {
                        AddLanguagePage()
                    } label: {
                        Text("Add Language")
                            .foregroundStyle(.tint)
                    }
                    .disabled(editMode.isEditing)
                    .accessibilityIdentifier("addLanguage")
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
                    VStack(alignment: .leading, spacing: 8) {
                        Text(settings.snapshot().sources.isEmpty
                            ? "Add the languages you see on your screen. Without any, TapGloss has to guess."
                            : "Languages you see on your screen. Each needs a download from Apple once.")
                        if settings.snapshot().sources.contains(where: { downloads.status(of: $0) == .missing })
                            || !downloads.recentlyAwaited.isEmpty {
                            DownloadHint()
                        }
                    }
                }

                Section {
                    Toggle("Prompt for new language when detected", isOn: $settings.offersLanguages)
                } footer: {
                    Text("When a screen is in a language that isn't listed, TapGloss asks if you want to add it.")
                }

                Section {
                    NavigationLink {
                        List {
                            LanguageCheckRows(
                                languages: plainLanguages,
                                selection: $settings.understoodLanguageCodes
                            )
                        }
                        .navigationTitle("Never translate")
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        LabeledContent("Never translate", value: summary(settings.understoodLanguageCodes.filter {
                            $0 != AppleLanguage.code(for: settings.target)
                        }))
                    }
                } footer: {
                    Text("For other languages you can read.")
                }

                Section {
                    NavigationLink { ShortcutSetupPage() } label: {
                        // A Shortcut has run. It may have been deleted since.
                        if shortcutHasRun {
                            LabeledContent("One-press translation") {
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                        .accessibilityHidden(true)
                                    Text("Looks set up")
                                }
                            }
                        } else {
                            Text("Set up one-press translation")
                        }
                    }
                    // The reminder stops for good once the Shortcut has run.
                    if !shortcutHasRun {
                        Toggle("Remind me to set it up", isOn: $settings.remindsAboutShortcut)
                    }
                    Toggle("Include original screenshot", isOn: $settings.includeOriginalInResult)
                } header: {
                    Text("Shortcut")
                } footer: {
                    Text("Swipe left or right in Quick Look to compare the translation with the original.")
                }

                Section {
                    HistoryToggle()
                    if settings.saveHistory {
                        HistoryLimitPicker()
                        Toggle("Allow History in iCloud backups", isOn: $settings.backsUpHistory)
                    }
                } header: {
                    Text("History")
                } footer: {
                    Text(settings.saveHistory
                        ? "Keeps screenshots and translations in this app, not in Photos. Turning it off deletes them. When History reaches its limit, the oldest entries are deleted. Backups to a computer follow the iCloud choice. Without a backup, History can't be restored or moved to a new iPhone."
                        : "Keeps screenshots and translations in this app, not in Photos. Turning it off deletes them.")
                }

                Section("Privacy") {
                    Text("Your screen is read and translated on this iPhone. This app doesn't send it anywhere.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Link("Privacy policy", destination: AppInfo.privacyPolicy)
                }

                Section {
                    NavigationLink("About") { AboutView() }
                        .accessibilityIdentifier("about")
                }
            }
            .environment(\.editMode, $editMode)
            .onChange(of: settings.snapshot().sourceLanguages.isEmpty) { _, isEmpty in
                if isEmpty { editMode = .inactive }
            }
            .watchesDownloads()
            .navigationTitle("Settings")
        }
    }
}
