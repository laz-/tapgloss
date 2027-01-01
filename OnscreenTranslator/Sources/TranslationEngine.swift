import Foundation
import Translation

/// The part of Apple's translation that this app relies on. Tests put a
/// stand-in behind it, because the simulator can't translate.
protocol TranslationEngine: Sendable {
    func status(from source: String, to target: String) async -> LanguageAvailability.Status
    /// Results in the order of `texts`.
    func translate(_ texts: [String], from source: String, to target: String, timeLimit: Double) async throws -> [String]
}

/// Apple's on-device translation, through a standalone session. It needs no
/// screen, so Shortcuts can run it in the background.
struct AppleTranslationEngine: TranslationEngine {
    func status(from source: String, to target: String) async -> LanguageAvailability.Status {
        await LanguageAvailability().status(
            from: Locale.Language(identifier: source),
            to: Locale.Language(identifier: target)
        )
    }

    /// The hard timeout makes a stuck model load an error instead of hanging
    /// the Shortcut.
    func translate(_ texts: [String], from source: String, to target: String, timeLimit: Double) async throws -> [String] {
        try await withTimeLimit(
            seconds: timeLimit,
            onTimeout: { TranslationError.timedOut(timeLimit) }
        ) {
            let session = TranslationSession(
                installedSource: Locale.Language(identifier: source),
                target: Locale.Language(identifier: target)
            )
            return Self.inOrder(try await session.translations(from: Self.requests(texts)), for: texts)
        }
    }

    static func requests(_ texts: [String]) -> [TranslationSession.Request] {
        texts.enumerated().map { TranslationSession.Request(sourceText: $1, clientIdentifier: String($0)) }
    }

    /// Texts without a response stay as they are.
    static func inOrder(_ responses: [TranslationSession.Response], for texts: [String]) -> [String] {
        var output = texts
        for response in responses {
            if let id = response.clientIdentifier, let index = Int(id), output.indices.contains(index) {
                output[index] = response.targetText
            }
        }
        return output
    }
}
