import AppIntents
import UIKit
import UniformTypeIdentifiers

struct TranslateCurrentScreenshotIntent: AppIntent {
    static let title: LocalizedStringResource = "Translate Current Screenshot"
    static let description = IntentDescription("Recognize text in a screenshot, translate it, and return the translated PNG, optionally followed by the original.")
    static let openAppWhenRun = false

    @Parameter(title: "Screenshot", description: "The image to translate.")
    var screenshot: IntentFile

    @Parameter(title: "Target Language", description: "Override the app's default target language. Leave blank to use Settings.")
    var targetLanguage: String?

    @Parameter(title: "Source App", description: "App that was in front when the screenshot was taken. Pass the result of Get Current App (run before Take Screenshot). Shown in History.")
    var sourceApp: String?

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        guard let image = UIImage(data: screenshot.data) else {
            throw TranslationError.unreadableImage
        }

        var settings = AppSettings.fromDefaults()
        if let override = targetLanguage?.trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            settings = AppSettings(
                targetLanguage: override,
                targetLanguageCode: settings.targetLanguageCode,
                endpoint: settings.endpoint,
                model: settings.model,
                ocrLanguages: settings.ocrLanguages,
                apiKey: settings.apiKey,
                preferOnDeviceTranslation: settings.preferOnDeviceTranslation,
                understoodLanguages: settings.understoodLanguages
            )
        }

        let output = try await processShortcutImage(image, settings: settings)
        guard let data = output.image.pngData() else {
            throw TranslationError.unreadableImage
        }

        // Keep a copy in the app's private History (app Documents, not Photos).
        let targetCode = LanguageDetector.baseCode(settings.targetLanguageCode).uppercased()
        let changedText = zip(output.boxes, output.translations)
            .filter { $0.0.text != $0.1 }
            .map { $0.0.text }
            .joined(separator: " ")
        let detectedSource = LanguageDetector.detect(changedText, allowed: settings.ocrLanguages)
            .map { LanguageDetector.baseCode($0).uppercased() }
        let languagePair = detectedSource.map { "\($0)→\(targetCode)" }
        let saveHistory = UserDefaults.standard.object(forKey: Keys.saveShortcutRunsToHistory) as? Bool ?? true
        if saveHistory { await MainActor.run {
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
        var files = [IntentFile(data: data, filename: "translated-screenshot.png", type: .png)]
        let includeOriginal = UserDefaults.standard.object(forKey: Keys.includeOriginalInResult) as? Bool ?? true
        if includeOriginal, let originalData = image.pngData() {
            files.append(IntentFile(data: originalData, filename: "original-screenshot.png", type: .png))
        }
        return .result(value: files)
    }

    private func processShortcutImage(_ image: UIImage, settings: AppSettings) async throws -> TranslationOutput {
        let working = ImageScaler.downscale(image)
        guard let workingCG = working.cgImage else {
            throw TranslationError.unreadableImage
        }
        let boxes = try await OCRService().recognizeText(in: workingCG, languageHints: settings.ocrLanguages)
        guard !boxes.isEmpty else {
            throw TranslationError.noTextFound
        }

        let result = try await BoxTranslator.translate(boxes: boxes, settings: settings)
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
