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

        var settings = AppSettings.fromDefaults()
        if let override = targetLanguage?.trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            guard let language = SupportedLanguage.match(override) else {
                throw TranslationError.requestFailed("\"\(override)\" isn't a language this app can translate into.")
            }
            settings = settings.withTarget(language.code)
        }

        // iOS ends a background intent after 30 seconds, with an error that
        // explains nothing. Stop just before that and say what happened.
        let started = Date()
        let runSettings = settings
        let output = try await withTimeLimit(
            seconds: Self.timeLimit,
            onTimeout: { TranslationError.timedOut(Self.timeLimit) }
        ) {
            try await ScreenshotTranslator.translate(
                image,
                settings: runSettings,
                deadline: started.addingTimeInterval(Self.translationTimeLimit)
            )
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
        var files = [IntentFile(data: data, filename: "\(titles.translated).png", type: .png)]
        let includeOriginal = UserDefaults.standard.object(forKey: Keys.includeOriginalInResult) as? Bool ?? true
        if includeOriginal, let originalData = image.pngData() {
            files.append(IntentFile(data: originalData, filename: "\(titles.original).png", type: .png))
        }
        return .result(value: files)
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
