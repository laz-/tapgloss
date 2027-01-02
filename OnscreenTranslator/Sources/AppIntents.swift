import AppIntents
import UIKit
import UniformTypeIdentifiers

struct TranslateCurrentScreenshotIntent: AppIntent {
    static let title: LocalizedStringResource = "Translate Current Screenshot"
    static let description = IntentDescription("Recognize text in a screenshot, translate it, and return the translated PNG, optionally followed by the original.", searchKeywords: ["Translate Screen", "Translate Screenshot"])
    static let openAppWhenRun = false

    private static let timeLimit: Double = 26
    /// Leaves time to draw the result, or to report why translation failed.
    private static let translationTimeLimit: Double = 23

    /// Connects to Take Screenshot when this action is added right after it.
    /// Without that, Shortcuts shows a file picker, and the screenshot is only
    /// offered after a long press.
    @Parameter(
        title: "Screenshot",
        description: "The image to translate.",
        supportedContentTypes: [.image],
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
    var screenshot: IntentFile

    @Parameter(title: "Target Language", description: "A language name or code, such as Korean or ko. Leave blank to use the app's setting.")
    var targetLanguage: String?

    @Parameter(title: "Source App", description: "App that was in front when the screenshot was taken. Pass the result of Get Current App (run before Take Screenshot). Shown in History.")
    var sourceApp: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Translate \(\.$screenshot)") {
            \.$targetLanguage
            \.$sourceApp
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        guard let opened = UIImage(data: screenshot.data) else {
            throw TranslationError.unreadableImage
        }
        let image = ImageScaler.upright(opened)
        ShortcutSetup.recordRun()

        var settings = AppSettings.fromDefaults()
        if let override = targetLanguage?.trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            guard let language = SupportedLanguage.match(typed: override) else {
                throw TranslationError.requestFailed(
                    String(localized: "\"\(override)\" isn't a language this app can translate into.")
                )
            }
            // Keeps the chosen variant when only the language is named.
            if override.contains("-") {
                settings = settings.withTarget(override)
            } else if language.code != settings.targetLanguageCode {
                settings = settings.withTarget(language.code)
            }
        }

        let output: TranslationOutput
        do {
            output = try await Self.translate(image, settings: settings)
        } catch TranslationError.languageOff(let code) {
            settings = try await askAbout(code, target: settings.target).withTarget(settings.target)
            output = try await Self.translate(image, settings: settings)
        }
        guard let data = output.image.pngData() else {
            throw TranslationError.unreadableImage
        }

        // Keep a copy in the app's private History (app Documents, not Photos).
        if AppSettings.savesHistory {
            await TranslationHistory.shared.save(
                output,
                original: image,
                settings: settings,
                sourceApp: sourceApp?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            )
        }

        // Translation first, so Quick Look opens on it; swipe for the original.
        // Quick Look shows the file names as titles.
        let titles = ResultTitles.forLanguage(settings.targetLanguageCode)
            .adding(build: ResultTitles.shownBuild)
        var files = [IntentFile(data: data, filename: "\(titles.translated).png", type: .png)]
        let includeOriginal = UserDefaults.standard.object(forKey: Keys.includeOriginalInResult) as? Bool ?? true
        if includeOriginal, let originalData = image.pngData() {
            files.append(IntentFile(data: originalData, filename: "\(titles.original).png", type: .png))
        }
        return .result(value: files)
    }

    /// iOS ends a background intent after 30 seconds, with an error that
    /// explains nothing. Stop just before that and say what happened.
    private static func translate(_ image: UIImage, settings: AppSettings) async throws -> TranslationOutput {
        let started = Date()
        return try await withTimeLimit(
            seconds: timeLimit,
            onTimeout: { TranslationError.timedOut(timeLimit) }
        ) {
            try await ScreenshotTranslator.translate(
                image,
                settings: settings,
                deadline: started.addingTimeInterval(translationTimeLimit)
            )
        }
    }

    /// Offers to turn a language on, over the app that's being translated.
    /// Cancel ends the run. Returns the settings to go on with.
    private func askAbout(_ code: String, target: String) async throws -> AppSettings {
        let id = await AppleLanguage.bestSource(for: code, target: target)
        let name = AppleLanguage.name(for: id)
        let turnOn = IntentChoiceOption(title: "Turn On \(name)", style: .default)
        let never = IntentChoiceOption(title: "Don't Ask Again", style: .default)
        let choice = try await requestChoice(
            between: [turnOn, never, .cancel],
            dialog: "This looks like \(AppleLanguage.nameInSentence(for: id)), which is off in TapGloss."
        )
        return await MainActor.run {
            let store = SettingsStore.shared
            if choice == turnOn { store.turnOn(id) } else { store.offersLanguages = false }
            return store.snapshot()
        }
    }
}

struct OnscreenTranslatorShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TranslateCurrentScreenshotIntent(),
            phrases: [
                "Translate current screenshot with \(.applicationName)",
                "Translate screen with \(.applicationName)"
            ],
            shortTitle: "Translate Screenshot",
            systemImageName: "text.viewfinder"
        )
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
