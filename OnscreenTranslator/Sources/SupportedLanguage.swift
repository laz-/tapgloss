import Foundation
import Vision

struct SupportedLanguage: Identifiable, Hashable, Sendable {
    let displayName: String
    let code: String
    let ocrCode: String

    var id: String { code }

    /// English name without the native spelling, e.g. "Korean".
    var name: String { SupportedLanguage.promptName(forCode: code) }

    init(displayName: String, code: String, ocrCode: String? = nil) {
        self.displayName = displayName
        self.code = code
        self.ocrCode = ocrCode ?? code
    }

    static let all: [SupportedLanguage] = [
        .init(displayName: "Arabic العربية", code: "ar", ocrCode: "ar-SA"),
        .init(displayName: "Chinese (Simplified) 简体中文", code: "zh-Hans"),
        .init(displayName: "Chinese (Traditional) 繁體中文", code: "zh-Hant"),
        .init(displayName: "Dutch Nederlands", code: "nl", ocrCode: "nl-NL"),
        .init(displayName: "English", code: "en", ocrCode: "en-US"),
        .init(displayName: "French Français", code: "fr", ocrCode: "fr-FR"),
        .init(displayName: "German Deutsch", code: "de", ocrCode: "de-DE"),
        .init(displayName: "Hindi हिन्दी", code: "hi", ocrCode: "hi-IN"),
        .init(displayName: "Indonesian Bahasa Indonesia", code: "id", ocrCode: "id-ID"),
        .init(displayName: "Italian Italiano", code: "it", ocrCode: "it-IT"),
        .init(displayName: "Japanese 日本語", code: "ja", ocrCode: "ja-JP"),
        .init(displayName: "Korean 한국어", code: "ko", ocrCode: "ko-KR"),
        .init(displayName: "Polish Polski", code: "pl", ocrCode: "pl-PL"),
        .init(displayName: "Portuguese Português", code: "pt", ocrCode: "pt-BR"),
        .init(displayName: "Russian Русский", code: "ru", ocrCode: "ru-RU"),
        .init(displayName: "Spanish Español", code: "es", ocrCode: "es-ES"),
        .init(displayName: "Thai ภาษาไทย", code: "th", ocrCode: "th-TH"),
        .init(displayName: "Turkish Türkçe", code: "tr", ocrCode: "tr-TR"),
        .init(displayName: "Ukrainian Українська", code: "uk", ocrCode: "uk-UA"),
        .init(displayName: "Vietnamese Tiếng Việt", code: "vi", ocrCode: "vi-VT")
    ]

    static func displayName(forCode code: String) -> String {
        match(code)?.displayName ?? code
    }

    static func promptName(forCode code: String) -> String {
        let raw = displayName(forCode: code)
        if raw.hasPrefix("Chinese (") {
            return raw.split(separator: " ").prefix(2).joined(separator: " ")
        }
        return raw.split(separator: " ").first.map(String.init) ?? raw
    }

    /// Finds a language by code ("ko", "ko-KR", "zh-TW") or English name ("Korean").
    static func match(_ text: String) -> SupportedLanguage? {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !wanted.isEmpty else { return nil }
        if let exact = all.first(where: {
            $0.code.lowercased() == wanted
                || $0.ocrCode.lowercased() == wanted
                || $0.displayName.lowercased() == wanted
        }) {
            return exact
        }
        if LanguageDetector.baseCode(wanted) == "zh" {
            let traditional = ["hant", "tw", "hk", "mo"].contains { wanted.contains($0) }
            return all.first { $0.code == (traditional ? "zh-Hant" : "zh-Hans") }
        }
        // "English (UK)"
        if let bracket = wanted.firstIndex(of: "("), bracket != wanted.startIndex {
            return match(String(wanted[..<bracket]))
        }
        if wanted == "chinese" { return all.first { $0.code == "zh-Hans" } }
        return all.first {
            $0.displayName.lowercased().split(separator: " ").first.map(String.init) == wanted
                || $0.code == LanguageDetector.baseCode(wanted)
        }
    }

    /// Like `match`, and also knows the names TapGloss's menus show, such as
    /// "Coreano" when those are in Spanish.
    static func match(typed text: String) -> SupportedLanguage? {
        func key(_ name: String) -> String {
            name.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .ofInterface)
        }
        return match(text) ?? all.first { key(AppleLanguage.name(for: $0.code)) == key(text) }
    }

    /// The phone's own language, when it can be translated into.
    static var deviceDefault: SupportedLanguage {
        Locale.preferredLanguages.lazy.compactMap { match($0) }.first
            ?? all.first { $0.code == "en" }!
    }
}

/// Languages this iPhone can actually read and translate, which varies by iOS
/// version.
@MainActor
final class LanguageCatalog: ObservableObject {
    static let shared = LanguageCatalog()

    /// Languages to translate into.
    @Published private(set) var targets = AppleLanguage.fallback
    /// Languages to translate from: Vision must be able to read them too.
    @Published private(set) var sources = AppleLanguage.fallback

    func load() async {
        targets = await AppleLanguage.supported()
        let readable = (try? VNRecognizeTextRequest().supportedRecognitionLanguages()) ?? []
        let readableBases = Set(readable.map(LanguageDetector.baseCode))
        sources = readable.isEmpty ? targets : targets.filter {
            readableBases.contains(LanguageDetector.baseCode($0.code))
        }
    }
}
