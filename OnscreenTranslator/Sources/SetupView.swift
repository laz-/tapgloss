import SwiftUI

enum ShortcutSetup {
    /// iCloud link to the finished Shortcut. A Shortcut stores the bundle ID of
    /// the app it uses, so this can only be made once the release ID is final.
    /// Until then the app shows how to build the Shortcut by hand.
    static let sharedShortcut: URL? = nil
    static let newShortcut = URL(string: "shortcuts://create-shortcut")!

    /// iOS doesn't tell an app which Shortcuts exist or what the Action Button
    /// runs. The first screenshot a Shortcut sends is the only sign that it's
    /// set up, so that's what the app remembers.
    static func recordRun(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: Keys.shortcutHasRun)
    }

    /// Recognizes a Shortcut that ran before the app remembered it. Only a
    /// Shortcut can supply the app name on a History entry.
    static func recordEarlierRun(from records: [TranslationRecord], in defaults: UserDefaults = .standard) {
        if records.contains(where: { $0.sourceApp != nil }) { recordRun(in: defaults) }
    }
}

/// First-launch setup: languages, downloads, the Shortcut, then History.
/// This replaces the main screen instead of covering it, because iOS shows its
/// language download prompt from the app's root view.
struct SetupView: View {
    @EnvironmentObject private var settings: SettingsStore
    @AppStorage(Keys.didCompleteSetup) private var didCompleteSetup = false
    @AppStorage(Keys.setupStep) private var storedStep = 0

    private enum Step: Int, CaseIterable {
        case languages, downloads, shortcut, history
    }

    private var step: Step { Step(rawValue: storedStep) ?? .languages }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .languages: LanguagesStep()
                case .downloads: DownloadsStep()
                case .shortcut: ShortcutStep()
                case .history: HistoryStep()
                }
            }
            .safeAreaInset(edge: .bottom) { continueButton }
            .toolbar {
                if step != .languages {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.left") {
                            storedStep = step.rawValue - 1
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Text("\(step.rawValue + 1) of \(Step.allCases.count)")
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
        }
    }

    private var needsLanguage: Bool { settings.snapshot().sourceLanguages.isEmpty }

    private var continueTitle: String {
        if needsLanguage { return "Choose a language to translate" }
        return step == .history ? "Done" : "Continue"
    }

    private var continueButton: some View {
        Button {
            if step == .history {
                // Record the choice even when the toggle wasn't touched.
                settings.saveHistory = settings.saveHistory
                didCompleteSetup = true
                storedStep = 0
            } else {
                storedStep = step.rawValue + 1
            }
        } label: {
            Text(continueTitle)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .disabled(needsLanguage)
        .padding()
        .background(.bar)
    }
}

private struct LanguagesStep: View {
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        List {
            Section {
                TargetLanguagePicker()
            } header: {
                Text("Translate into")
            }
            Section {
                SourceLanguageRows()
            } header: {
                Text("Translate from")
            } footer: {
                Text("Choose the languages you see on your screen. A few is best, because the app checks each piece of text against all of them.")
            }
        }
        .navigationTitle("Welcome to TapGloss")
    }
}

private struct DownloadsStep: View {
    var body: some View {
        List {
            Section {
                LanguageDownloadRows()
            } footer: {
                Text("Your screen is read and translated on this iPhone. Apple's language downloads make that work, even offline. You can also do this later in Settings.")
            }
        }
        .navigationTitle("Download languages")
    }
}

private struct ShortcutStep: View {
    var body: some View {
        ScrollView {
            ShortcutInstructions()
                .padding()
        }
        .navigationTitle("One-press translation")
    }
}

/// The same instructions after setup, opened from Translate or Settings.
struct ShortcutSetupPage: View {
    var body: some View {
        ScrollView {
            ShortcutInstructions()
                .padding()
        }
        .navigationTitle("One-press translation")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct HistoryStep: View {
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        List {
            Section {
                Toggle("Save translations to History", isOn: $settings.saveHistory)
            } footer: {
                Text("History keeps the screenshot, the translation and the text on this iPhone until you delete them. Screens can hold private things, so leave this off if you only need the quick look.")
            }
        }
        .navigationTitle("Keep a history?")
    }
}

// MARK: - Shared with Settings and the Translate tab

struct TargetLanguagePicker: View {
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var catalog = LanguageCatalog.shared

    var body: some View {
        Picker("Language", selection: $settings.targetLanguageCode) {
            ForEach(catalog.targets) { language in
                Text(language.displayName).tag(language.code)
            }
        }
    }
}

struct SourceLanguageRows: View {
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var catalog = LanguageCatalog.shared

    var body: some View {
        LanguageCheckRows(
            languages: catalog.sources.filter { $0.code != settings.targetLanguageCode },
            selection: $settings.sourceLanguageCodes
        )
    }
}

struct LanguageCheckRows: View {
    let languages: [SupportedLanguage]
    @Binding var selection: [String]

    var body: some View {
        ForEach(languages) { language in
            let isSelected = selection.contains(language.code)
            Button {
                if isSelected {
                    selection.removeAll { $0 == language.code }
                } else {
                    selection.append(language.code)
                }
            } label: {
                HStack {
                    Text(language.displayName)
                        .foregroundStyle(Color.primary)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                    }
                }
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

struct LanguageDownloadRows: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.scenePhase) private var scenePhase

    private enum Status {
        case checking, ready, missing, downloading, unsupported
    }

    @State private var statuses: [String: Status] = [:]
    @State private var checkedTarget = ""
    @State private var errorMessage: String?

    private var sources: [String] { settings.snapshot().sourceLanguages }

    var body: some View {
        ForEach(sources, id: \.self) { code in
            HStack {
                Text("\(SupportedLanguage.promptName(forCode: code)) → \(settings.snapshot().targetLanguage)")
                Spacer()
                switch statuses[code] ?? .checking {
                case .checking, .downloading:
                    ProgressView()
                case .ready:
                    Label("Ready", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .unsupported:
                    Text("Not available")
                        .foregroundStyle(.secondary)
                case .missing:
                    Button("Download") { Task { await download(code) } }
                        .buttonStyle(.bordered)
                        // iOS can only show one download prompt at a time.
                        .disabled(statuses.values.contains(.downloading))
                }
            }
        }
        .task(id: sources + [settings.targetLanguageCode, "\(scenePhase)"]) {
            if scenePhase == .active { await watch() }
        }
        if let errorMessage {
            Text(errorMessage)
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }

    /// Keeps the rows right while they're on screen. iOS can call an installed
    /// language missing while its translation service starts, so a download is
    /// only offered after several checks agree. Checking goes on after that, to
    /// notice languages that finish downloading or arrive some other way.
    private func watch() async {
        let target = settings.targetLanguageCode
        if checkedTarget != target {
            checkedTarget = target
            statuses = statuses.filter { $0.value == .downloading }
        }
        var checks = 0
        while !Task.isCancelled {
            checks += 1
            for code in sources where statuses[code] != .downloading {
                let result = await status(code, target: target)
                // A download may have started in the meantime.
                guard !Task.isCancelled, statuses[code] != .downloading else { continue }
                if result == .ready || checks >= 4 { statuses[code] = result }
            }
            if sources.allSatisfy({ statuses[$0] == .ready }) { return }
            try? await Task.sleep(for: .seconds(checks < 4 ? 0.7 : 3))
        }
    }

    private func status(_ code: String, target: String) async -> Status {
        if await AppleTranslationService.isInstalled(source: code, target: target) { return .ready }
        return await AppleTranslationService.canTranslate(source: code, target: target) ? .missing : .unsupported
    }

    private func download(_ code: String) async {
        let target = settings.targetLanguageCode
        errorMessage = nil
        statuses[code] = .downloading
        do {
            try await AppleTranslationService().download(source: code, target: target)
        } catch let error where error is CancellationError || (error as? CocoaError)?.code == .userCancelled {
            // Closing Apple's download sheet isn't a failure.
        } catch {
            errorMessage = "\(SupportedLanguage.promptName(forCode: code)) didn't download. \(error.localizedDescription)"
        }
        let result = await status(code, target: target)
        if result == .ready { errorMessage = nil }
        statuses[code] = result
    }
}

struct ShortcutInstructions: View {
    @AppStorage(Keys.shortcutHasRun) private var shortcutHasRun = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let link = ShortcutSetup.sharedShortcut {
                Text("Add the ready-made Shortcut, then choose the button that runs it.")
                    .foregroundStyle(.secondary)
                Link(destination: link) {
                    Label("Add Shortcut", systemImage: "plus.square.on.square")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("Create a Shortcut with these three actions, in order. If Shortcuts asks you to describe one, tap Edit.")
                    .foregroundStyle(.secondary)

                step("camera.viewfinder", "Take Screenshot")
                step("character.bubble", "Translate Current Screenshot",
                     detail: "Search for TapGloss to find it. Add it right after Take Screenshot so it uses that picture.")
                step("eye", "Quick Look",
                     detail: "Swipe to compare with the original")

                Text("Optional, to see app names in History:")
                    .foregroundStyle(.secondary)
                step("app.badge", "Get Current App",
                     detail: "Drag it above Take Screenshot. Then tap the arrow on Translate, tap Source App and choose Current App.")

                Link(destination: ShortcutSetup.newShortcut) {
                    Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            Divider()

            Text("Then choose how to run it:")
                .foregroundStyle(.secondary)
            step("button.programmable", "Action Button",
                 detail: "Settings → Action Button → Shortcut")
            step("hand.tap", "Back Tap, on any iPhone",
                 detail: "Settings → Accessibility → Touch → Back Tap")

            Divider()

            if shortcutHasRun {
                Label("Your Shortcut has sent TapGloss a screenshot, so it's connected.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Text("Run it once to check. A check mark appears here when its screenshot reaches TapGloss.")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func step(_ icon: String, _ title: String, detail: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(.tint)
                .frame(width: 36, height: 36)
                .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
