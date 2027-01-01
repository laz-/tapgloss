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
        deadline: Date? = nil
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
        let translated = try await AppleTranslationService().translate(
            subset,
            targetLanguageCode: settings.targetLanguageCode,
            allowedSourceLanguages: allowedDetectionLanguages,
            deadline: deadline
        )

        var output = texts
        var unchangedCount = 0
        for (offset, originalIndex) in toTranslate.enumerated() {
            guard offset < translated.count else {
                // A short response leaves this region in the original language;
                // include it in the partial-failure warning.
                unchangedCount += 1
                continue
            }
            output[originalIndex] = translated[offset]
            if translated[offset] == texts[originalIndex] { unchangedCount += 1 }
        }

        let attempted = toTranslate.count
        let unchangedRatio = attempted > 0 ? Double(unchangedCount) / Double(attempted) : 0
        let note: String?
        if attempted >= 5, unchangedRatio > 0.2 {
            note = "\(unchangedCount) of \(attempted) text regions could not be translated and were left in the original language."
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
