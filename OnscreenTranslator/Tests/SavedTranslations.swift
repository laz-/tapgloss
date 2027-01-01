import Foundation
import Translation
@testable import OnscreenTranslator

/// Real translations of the texts in `ScreenCase.all`, for tests to replay.
/// `SavedTranslations.json` holds Apple's, recorded on a Mac by
/// `scripts/sync-translations`. `ArgosTranslations.json` is made in CI by
/// `scripts/argos-translations.py` for the texts Apple's are missing for.
struct SavedTranslations: Decodable {
    struct Recording: Decodable {
        var recordedOn: String?
        var recordedWith: String?
        /// Every text a test screen sends. Null until it has been translated.
        var phrases: [String: String?]
    }

    /// By target language, then source language.
    var translations: [String: [String: Recording]]

    static let apple = load("SavedTranslations")
    static let argos = load("ArgosTranslations")

    func phrases(from source: String, to target: String) -> [String: String?] {
        translations[target]?[source]?.phrases ?? [:]
    }

    private static func load(_ name: String) -> SavedTranslations {
        guard let url = Bundle(for: SavedTranslationEngine.self).url(forResource: name, withExtension: "json") else {
            return SavedTranslations(translations: [:])
        }
        return try! JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }
}

/// Answers with Apple's saved translation if there is one, and Argos
/// Translate's if not. A text without either comes back unchanged.
final class SavedTranslationEngine: TranslationEngine, @unchecked Sendable {
    enum Origin: String, CaseIterable {
        case apple, argos, none
    }

    /// What a text that isn't listed was on the screen, if Vision misread it.
    private let misread: String?
    private let lock = NSLock()
    private var found: [String: Origin] = [:]

    init(for screen: ScreenCase) { misread = screen.misread.count == 1 ? screen.misread.first : nil }

    /// Where the answer to each text came from.
    var origins: [String: Origin] { lock.withLock { found } }

    func status(from source: String, to target: String) async -> LanguageAvailability.Status { .installed }

    func translate(_ texts: [String], from source: String, to target: String, timeLimit: Double) async throws -> [String] {
        texts.map { text in
            var (answer, origin) = Self.answer(text, from: source, to: target)
            if answer == nil, let misread {
                (answer, origin) = Self.answer(misread, from: source, to: target)
            }
            lock.withLock { found[text] = origin }
            return answer ?? text
        }
    }

    static func answer(_ text: String, from source: String, to target: String) -> (String?, Origin) {
        if let saved = SavedTranslations.apple.phrases(from: source, to: target)[text] ?? nil { return (saved, .apple) }
        if let saved = SavedTranslations.argos.phrases(from: source, to: target)[text] ?? nil { return (saved, .argos) }
        return (nil, .none)
    }
}
