import UIKit

struct TranslationOutput: Sendable {
    let image: UIImage
    let boxes: [RecognizedTextBox]
    let translations: [String]
    /// Non-nil when at least one translation likely failed (i.e. the rendered
    /// output still contains source-script text). Surfaced to the user as a
    /// non-fatal warning.
    let partialFailureNote: String?
}

extension TranslationOutput {
    var translatedText: String {
        Transcript.make(rects: boxes.map(\.rect), texts: translations)
    }

    var originalText: String {
        Transcript.make(rects: boxes.map(\.rect), texts: boxes.map(\.text))
    }

    /// e.g. "KO→EN", from the text that changed.
    func languagePair(for settings: AppSettings) -> String? {
        let changed = zip(boxes, translations)
            .filter { $0.0.text != $0.1 }
            .map(\.0.text)
            .joined(separator: " ")
        return LanguageDetector.detect(changed, allowed: BoxTranslator.relevantLanguageCodes(for: settings)).map {
            "\(LanguageDetector.baseCode($0).uppercased())→\(LanguageDetector.baseCode(settings.targetLanguageCode).uppercased())"
        }
    }
}

enum ProcessingStage: Sendable {
    case recognizing, downloading, translating, rendering

    var title: String {
        switch self {
        case .recognizing: String(localized: "Reading the text…")
        case .downloading: String(localized: "Downloading the language…")
        case .translating: String(localized: "Translating…")
        case .rendering: String(localized: "Drawing the result…")
        }
    }
}

/// From screenshot to translated screenshot, for both the Shortcut and the app.
enum ScreenshotTranslator {
    static func translate(
        _ image: UIImage,
        settings: AppSettings,
        deadline: Date? = nil,
        engine: any TranslationEngine = AppleTranslationEngine(),
        onStage: @MainActor @Sendable (ProcessingStage) -> Void = { _ in }
    ) async throws -> TranslationOutput {
        let working = ImageScaler.downscale(image)
        guard let source = working.cgImage else {
            throw TranslationError.unreadableImage
        }

        await onStage(.recognizing)
        let boxes = try await OCRService().recognizeText(in: source, languageHints: settings.ocrLanguages)
        // iOS reads most languages even when they weren't asked for, so the text
        // itself shows when a language is missing.
        if let language = LanguageFinder.languageToOffer(in: boxes.map(\.text), settings: settings),
           await engine.status(from: language.code, to: settings.target) != .unsupported {
            throw TranslationError.languageOff(language.code)
        }
        guard !boxes.isEmpty else {
            throw TranslationError.noTextFound
        }

        await onStage(.translating)
        let result = try await BoxTranslator.translate(
            boxes: boxes,
            settings: settings,
            deadline: deadline,
            engine: engine
        )

        // An identical copy labeled "Translated" would only confuse.
        guard result.translations != boxes.map(\.text) else {
            throw TranslationError.nothingToTranslate
        }

        await onStage(.rendering)
        let rendered = try ScreenshotRenderer().render(
            source: source,
            boxes: boxes,
            translations: result.translations,
            skippedIndices: result.skipped
        )
        return TranslationOutput(
            image: UIImage(cgImage: rendered, scale: working.scale, orientation: working.imageOrientation),
            boxes: boxes,
            translations: result.translations,
            partialFailureNote: result.note
        )
    }
}

/// Shared "filter → translate → splice" used by both the AppIntent and the
/// in-app manual flow. Keeps logic identical in both entry points.
enum BoxTranslator {
    /// Translates only the boxes whose detected language is not in the user's
    /// "understood" list. Returns the full translation list aligned with
    /// `boxes` AND a diagnostic note if more than 20% of the attempted boxes
    /// came back unchanged in the source script.
    /// `deadline` limits Apple Translation for Shortcut runs.
    @MainActor
    static func translate(
        boxes: [RecognizedTextBox],
        settings: AppSettings,
        deadline: Date? = nil,
        engine: any TranslationEngine = AppleTranslationEngine()
    ) async throws -> (translations: [String], note: String?, skipped: Set<Int>) {
        let texts = boxes.map(\.text)
        let understood = settings.understoodLanguages
        // Constrain NL detection to languages we actually care about so a Latin
        // brand name doesn't get classified as Indonesian / Tagalog / etc. and
        // route to an unrelated translation model.
        let allowedDetectionLanguages = relevantLanguageCodes(for: settings)
        let toTranslate = LanguageDetector.indicesToTranslate(
            in: texts,
            understood: understood,
            allowedDetectionLanguages: allowedDetectionLanguages
        )
        let skipped = Set(0..<texts.count).subtracting(toTranslate)
        guard !toTranslate.isEmpty else { return (texts, nil, skipped) }

        let subset = toTranslate.map { texts[$0] }
        let translated = try await AppleTranslationService(engine: engine).translate(
            subset,
            targetLanguageCode: settings.target,
            allowedSourceLanguages: allowedDetectionLanguages,
            variants: settings.variants,
            deadline: deadline
        )

        var output = texts
        var unchangedCount = 0
        for (offset, originalIndex) in toTranslate.enumerated() where offset < translated.count {
            if translated[offset] == texts[originalIndex] {
                unchangedCount += 1
            } else {
                // The result is laid out to fit, so its own line breaks don't help.
                output[originalIndex] = translated[offset]
                    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }
        }

        let attempted = toTranslate.count
        let unchangedRatio = attempted > 0 ? Double(unchangedCount) / Double(attempted) : 0
        let note: String?
        if attempted >= 5, unchangedRatio > 0.2 {
            note = String(localized: "\(unchangedCount) of \(attempted) text regions could not be translated and were left in the original language.")
        } else {
            note = nil
        }
        return (output, note, skipped)
    }

    /// Languages that detection may choose among for this screenshot, which
    /// stops it labeling short Latin tokens as Indonesian or Tagalog. Empty
    /// (no limit) until the user has picked languages.
    static func relevantLanguageCodes(for settings: AppSettings) -> [String] {
        guard !settings.sourceLanguages.isEmpty else { return [] }
        return settings.sourceLanguages + settings.understoodLanguages
    }
}
