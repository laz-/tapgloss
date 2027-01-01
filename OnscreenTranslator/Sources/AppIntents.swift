import AppIntents
import UIKit
import UniformTypeIdentifiers

struct TranslateCurrentScreenshotIntent: AppIntent {
    static let title: LocalizedStringResource = "Translate Current Screenshot"
    static let description = IntentDescription("Recognize text in a screenshot, translate it, and return the translated PNG, optionally followed by the original.")
    static let openAppWhenRun = false

    private static let timeLimit: Double = 26
    /// Leaves time to draw the result, or to report why translation failed.
    private static let translationTimeLimit: Double = 23

    @Parameter(title: "Screenshot", description: "The image to translate.")
    var screenshot: IntentFile

    @Parameter(title: "Target Language", description: "A language name or code, such as Korean or ko. Leave blank to use the app's setting.")
    var targetLanguage: String?

    @Parameter(title: "Source App", description: "App that was in front when the screenshot was taken. Pass the result of Get Current App (run before Take Screenshot). Shown in History.")
    var sourceApp: String?

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        guard let image = UIImage(data: screenshot.data) else {
            throw TranslationError.unreadableImage
        }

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
            try await Self.processShortcutImage(
                image,
                settings: runSettings,
                deadline: started.addingTimeInterval(Self.translationTimeLimit)
            )
        }
        guard let data = output.image.pngData() else {
            throw TranslationError.unreadableImage
        }

        // Keep a copy in the app's private History (app Documents, not Photos).
        let targetCode = LanguageDetector.baseCode(settings.targetLanguageCode).uppercased()
        let changedText = zip(output.boxes, output.translations)
            .filter { $0.0.text != $0.1 }
            .map { $0.0.text }
            .joined(separator: " ")
        let detectedSource = LanguageDetector.detect(changedText, allowed: BoxTranslator.relevantLanguageCodes(for: settings))
            .map { LanguageDetector.baseCode($0).uppercased() }
        let languagePair = detectedSource.map { "\($0)→\(targetCode)" }
        if AppSettings.savesHistory { await MainActor.run {
            try? TranslationHistory.shared.add(
                outputImage: output.image,
                sourceImage: image,
                targetLanguage: settings.targetLanguage,
                recognizedCount: output.boxes.count,
                sourceApp: sourceApp?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                languagePair: languagePair,
                translatedText: Transcript.make(rects: output.boxes.map(\.rect), texts: output.translations),
                originalText: Transcript.make(rects: output.boxes.map(\.rect), texts: output.boxes.map(\.text))
            )
        } }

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

    private static func processShortcutImage(
        _ image: UIImage,
        settings: AppSettings,
        deadline: Date
    ) async throws -> TranslationOutput {
        let working = ImageScaler.downscale(image)
        guard let workingCG = working.cgImage else {
            throw TranslationError.unreadableImage
        }
        let boxes = try await OCRService().recognizeText(in: workingCG, languageHints: settings.ocrLanguages)
        guard !boxes.isEmpty else {
            throw TranslationError.noTextFound
        }

        let result = try await BoxTranslator.translate(
            boxes: boxes,
            settings: settings,
            deadline: deadline
        )
        let renderedCG = try ScreenshotRenderer().render(
            source: workingCG,
            boxes: boxes,
            translations: result.translations,
            skippedIndices: result.skipped
        )
        let rendered = UIImage(cgImage: renderedCG, scale: working.scale, orientation: working.imageOrientation)
        return TranslationOutput(
            image: rendered,
            boxes: boxes,
            translations: result.translations,
            partialFailureNote: result.note
        )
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
