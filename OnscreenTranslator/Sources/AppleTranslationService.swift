import Foundation
import Translation

@MainActor
struct AppleTranslationService {
    /// Waits between on-device attempts. When iOS has just started its
    /// translation service, installed languages can briefly report as still
    /// downloading (TranslationErrorDomain 16), and it clears within a second.
    private static let retryDelays: [Double] = [0.5, 1, 2, 4]

    var engine: any TranslationEngine = AppleTranslationEngine()

    /// The `.translationTask` host only works while the app is on screen.
    private var canUseHost: Bool {
        engine is AppleTranslationEngine && AppleTranslationCoordinator.shared.isHostVisible()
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
        variants: (String) -> [String] = { [$0] },
        deadline: Date? = nil
    ) async throws -> [String] {
        let targetBase = LanguageDetector.baseCode(targetLanguageCode)
        // Detect each text's source language and skip those that already match
        // the target or look like pure numerics/URLs/handles. Require at least
        // 2 letters/CJK glyphs of evidence in the text before honouring the
        // detected language — otherwise one stray Korean glyph mixed into a
        // Thai paragraph would spawn an entire Korean session.
        let sourcePerIndex: [String?] = texts.map { text in
            if LanguageDetector.shouldSkipTranslation(text) || !LanguageDetector.hasEnoughLetters(text) { return nil }
            guard let detected = LanguageDetector.detect(text, allowed: allowedSourceLanguages) else { return nil }
            if LanguageDetector.baseCode(detected) == targetBase { return nil }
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

        for (code, indices) in groups {
            // A text shows that it's English, but not whether it's US or UK.
            let choices = variants(code)
            var sourceCode = choices.first ?? code
            var status = await engine.status(from: sourceCode, to: targetLanguageCode)
            for other in choices.dropFirst() where status != .installed {
                let otherStatus = await engine.status(from: other, to: targetLanguageCode)
                if otherStatus == .installed { (sourceCode, status) = (other, otherStatus) }
            }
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

            let batch = indices.map { texts[$0] }

            // An installed pair can be translated with a standalone
            // session — no foreground app / SwiftUI host needed, so Shortcuts
            // can run this fully in the background.
            var results: [String]?
            if status == .installed || !canUseHost {
                let limit = deadline ?? Date().addingTimeInterval(40)
                do {
                    results = try await retrying(delays: Self.retryDelays, until: limit) {
                        // Check again each time: the same startup glitch can
                        // make an installed pair look like a missing one.
                        guard await engine.status(from: sourceCode, to: targetLanguageCode) == .installed else {
                            throw TranslationError.appleLanguageUnavailable(
                                String(localized: "It isn't downloaded yet. Open TapGloss and download it in Settings.")
                            )
                        }
                        return try await engine.translate(
                            batch,
                            from: sourceCode,
                            to: targetLanguageCode,
                            timeLimit: min(20, limit.timeIntervalSinceNow)
                        )
                    }
                } catch {
                    directFailures.append(error.localizedDescription)
                }
            }

            if results == nil, canUseHost {
                // Without a deadline the user is in the app and may be
                // downloading the languages, so allow several minutes.
                let prepare = status == .supported
                let timeLimit = min(deadline?.timeIntervalSinceNow ?? .infinity, prepare ? 600 : 15)
                let responses = try? await runBatch(
                    configuration: .init(
                        source: Locale.Language(identifier: sourceCode),
                        target: Locale.Language(identifier: targetLanguageCode)
                    ),
                    requests: AppleTranslationEngine.requests(batch),
                    prepare: prepare,
                    timeLimit: timeLimit
                )
                results = responses.map { AppleTranslationEngine.inOrder($0, for: batch) }
            }

            guard let results else {
                unsupportedLanguages.append(sourceCode)
                continue
            }

            for (index, result) in zip(indices, results) {
                output[index] = result
                translatedAtLeastOne = true
            }
        }

        if !translatedAtLeastOne {
            let names = unsupportedLanguages.map(AppleLanguage.nameInSentence).sorted().joined(separator: ", ")
            let target = AppleLanguage.nameInSentence(for: targetLanguageCode)
            let failure = names.isEmpty
                ? String(localized: "Couldn't translate this screen to \(target).")
                : String(localized: "Couldn't translate \(names) to \(target).")
            throw TranslationError.appleLanguageUnavailable(
                ([failure] + Set(directFailures).sorted()).joined(separator: " ")
            )
        }
        return output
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
