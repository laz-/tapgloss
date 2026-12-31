import Foundation
import Translation
import UIKit

@MainActor
struct AppleTranslationService {
    /// Waits between on-device attempts. When iOS has just started its
    /// translation service, installed languages can briefly report as still
    /// downloading (TranslationErrorDomain 16), and it clears within a second.
    private static let retryDelays: [Double] = [0.5, 1, 2, 4]

    /// The `.translationTask` host only works while the app is on screen.
    private var canUseHost: Bool {
        UIApplication.shared.applicationState != .background
    }

    /// Translate the texts the caller has already decided need translating.
    /// Texts are grouped by detected source language so a screenshot with
    /// Thai + Japanese + English all gets translated correctly. Each language
    /// group runs its own `TranslationSession`; texts whose source language
    /// is unsupported are returned unchanged. `deadline` is set for Shortcut
    /// runs, which iOS stops after 30 seconds.
    func translate(
        _ texts: [String],
        targetLanguageCode: String,
        allowedSourceLanguages: [String] = [],
        deadline: Date? = nil
    ) async throws -> [String] {
        let targetBase = LanguageDetector.baseCode(targetLanguageCode)
        // Detect each text's source language and skip those that already match
        // the target or look like pure numerics/URLs/handles. Require at least
        // 2 letters/CJK glyphs of evidence in the text before honouring the
        // detected language — otherwise one stray Korean glyph mixed into a
        // Thai paragraph would spawn an entire Korean session.
        let sourcePerIndex: [String?] = texts.map { text in
            if LanguageDetector.shouldSkipTranslation(text) { return nil }
            guard let detected = LanguageDetector.detect(text, allowed: allowedSourceLanguages) else { return nil }
            if LanguageDetector.baseCode(detected) == targetBase { return nil }
            let evidence = text.unicodeScalars.filter {
                CharacterSet.letters.contains($0) ||
                (0x3040...0x9FFF).contains($0.value) ||
                (0xAC00...0xD7AF).contains($0.value)
            }.count
            guard evidence >= 2 else { return nil }
            return detected
        }

        // Group indices by source language base code.
        var groups: [String: [Int]] = [:]
        for (i, src) in sourcePerIndex.enumerated() {
            guard let src else { continue }
            // Simplified and Traditional Chinese are separate downloads.
            let base = LanguageDetector.baseCode(src)
            groups[base == "zh" ? src : base, default: []].append(i)
        }
        // Everything is already readable, or isn't language at all.
        guard !groups.isEmpty else { return texts }

        var output = texts
        var translatedAtLeastOne = false
        var unsupportedLanguages: [String] = []
        var directFailures: [String] = []
        let availability = LanguageAvailability()
        let target = Locale.Language(identifier: targetLanguageCode)

        for (sourceCode, indices) in groups {
            let source = Locale.Language(identifier: sourceCode)
            let status = await availability.status(from: source, to: target)
            switch status {
            case .unsupported:
                unsupportedLanguages.append(sourceCode)
                continue
            case .installed, .supported:
                break
            @unknown default:
                unsupportedLanguages.append(sourceCode)
                continue
            }

            let configuration = TranslationSession.Configuration(source: source, target: target)
            let requests = indices.map { index in
                TranslationSession.Request(sourceText: texts[index], clientIdentifier: String(index))
            }

            // An installed pair can be translated with a standalone
            // session — no foreground app / SwiftUI host needed, so Shortcuts
            // can run this fully in the background.
            var responses: [TranslationSession.Response]?
            if status == .installed || !canUseHost {
                let limit = deadline ?? Date().addingTimeInterval(40)
                do {
                    responses = try await retrying(delays: Self.retryDelays, until: limit) {
                        // Check again each time: the same startup glitch can
                        // make an installed pair look like a missing one.
                        guard await availability.status(from: source, to: target) == .installed else {
                            throw TranslationError.appleLanguageUnavailable(
                                "It isn't downloaded yet. Open the app and download it in Settings."
                            )
                        }
                        return try await Self.directTranslate(
                            source: source,
                            target: target,
                            requests: requests,
                            timeLimit: min(20, limit.timeIntervalSinceNow)
                        )
                    }
                } catch {
                    directFailures.append(error.localizedDescription)
                }
            }

            if responses == nil, canUseHost {
                // Without a deadline the user is in the app and may be
                // downloading the languages, so allow several minutes.
                let prepare = status == .supported
                let timeLimit = min(deadline?.timeIntervalSinceNow ?? .infinity, prepare ? 600 : 15)
                responses = try? await runBatch(
                    configuration: configuration,
                    requests: requests,
                    prepare: prepare,
                    timeLimit: timeLimit
                )
            }

            guard let responses else {
                unsupportedLanguages.append(sourceCode)
                continue
            }

            for response in responses {
                if let id = response.clientIdentifier, let index = Int(id) {
                    output[index] = response.targetText
                    translatedAtLeastOne = true
                }
            }
        }

        if !translatedAtLeastOne {
            let names = unsupportedLanguages.map(SupportedLanguage.promptName).sorted().joined(separator: ", ")
            let target = SupportedLanguage.promptName(forCode: targetLanguageCode)
            throw TranslationError.appleLanguageUnavailable(
                (["Couldn't translate \(names.isEmpty ? "this screen" : names) to \(target)."] + Set(directFailures).sorted())
                    .joined(separator: " ")
            )
        }
        return output
    }

    /// Standalone session with a hard timeout, so a stuck model load
    /// surfaces as an error instead of hanging the Shortcut.
    private static func directTranslate(
        source: Locale.Language,
        target: Locale.Language,
        requests: [TranslationSession.Request],
        timeLimit: Double
    ) async throws -> [TranslationSession.Response] {
        try await withTimeLimit(
            seconds: timeLimit,
            onTimeout: { TranslationError.timedOut(timeLimit) }
        ) {
            let session = TranslationSession(installedSource: source, target: target)
            return try await session.translations(from: requests)
        }
    }

    // MARK: - Downloads

    static func isInstalled(source: String, target: String) async -> Bool {
        await LanguageAvailability().status(
            from: Locale.Language(identifier: source),
            to: Locale.Language(identifier: target)
        ) == .installed
    }

    static func canTranslate(source: String, target: String) async -> Bool {
        await LanguageAvailability().status(
            from: Locale.Language(identifier: source),
            to: Locale.Language(identifier: target)
        ) != .unsupported
    }

    /// Asks iOS to download a language pair. iOS shows its own prompt, so this
    /// only works while the app is on screen.
    func download(source: String, target: String) async throws {
        _ = try await runBatch(
            configuration: .init(
                source: Locale.Language(identifier: source),
                target: Locale.Language(identifier: target)
            ),
            requests: [],
            prepare: true,
            timeLimit: 600
        )
    }

    // MARK: - Session batch

    /// Run a translation batch through SwiftUI's `.translationTask` host
    /// (mounted on the app's root view by `AppleTranslationCoordinator`). The
    /// `TranslationSession` is used only inside the `.translationTask` closure
    /// — required by the framework, which fatal-errors if the session is
    /// touched after that closure returns.
    private func runBatch(
        configuration: TranslationSession.Configuration,
        requests: [TranslationSession.Request],
        prepare: Bool,
        timeLimit: Double
    ) async throws -> [TranslationSession.Response] {
        try await withTimeLimit(
            seconds: timeLimit,
            onTimeout: { TranslationError.timedOut(timeLimit) }
        ) {
            try await AppleTranslationCoordinator.shared.translateBatch(
                configuration: configuration,
                requests: requests,
                prepare: prepare
            )
        }
    }
}
