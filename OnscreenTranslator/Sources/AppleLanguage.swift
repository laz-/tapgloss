import Foundation
import Translation
import Vision

/// A language as Apple's Translate app lists it, such as English (US). Each is
/// a download of its own. The rest of the app only tells English from Spanish,
/// by `SupportedLanguage.code`, because that's all a text shows.
struct AppleLanguage: Identifiable, Hashable, Sendable {
    /// What Apple's translation is asked for, such as "en-US".
    let id: String

    var name: String { Self.name(for: id) }
    /// Without the variant, such as "en".
    var code: String { Self.code(for: id) }

    init(id: String) { self.id = id }

    init(_ language: Locale.Language) {
        let base = language.languageCode?.identifier ?? language.minimalIdentifier
        let full = Locale.Language(identifier: language.maximalIdentifier)
        if base == "zh" {
            id = full.script?.identifier == "Hant" ? "zh-Hant" : "zh-Hans" // Not translated
        } else if let region = language.region ?? full.region {
            id = "\(base)-\(region.identifier)"
        } else {
            id = base
        }
    }

    static func code(for id: String) -> String { SupportedLanguage.match(id)?.code ?? id }

    /// The name in Apple's Translate app, in the language of TapGloss's menus. A
    /// plain code such as "en" gets no variant. For lists and buttons.
    static func name(for id: String) -> String { name(for: id, in: .ofInterface) }

    static func name(for id: String, in locale: Locale) -> String {
        let name = plainName(for: id, in: locale)
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }

    /// For use within a sentence, where many languages write "english".
    static func nameInSentence(for id: String) -> String { nameInSentence(for: id, in: .ofInterface) }

    static func nameInSentence(for id: String, in locale: Locale) -> String {
        let name = plainName(for: id, in: locale)
        // iOS has "Tiếng Anh" even for sentences.
        guard locale.language.languageCode == .vietnamese else { return name }
        return name.prefix(1).lowercased(with: locale) + name.dropFirst()
    }

    private static func plainName(for id: String, in locale: Locale) -> String {
        let code = code(for: id)
        if code.hasPrefix("zh") { return chinese(code, in: locale) }
        let name = locale.localizedString(forLanguageCode: code) ?? SupportedLanguage.promptName(forCode: code)
        let parts = id.split(separator: "-")
        guard parts.count > 1, let region = parts.last.map(String.init), Self.named.contains(code) || !isUsual(region, for: code)
        else { return name }
        let menus = Bundle.forInterface(in: locale)
        let short = switch region {
        case "US": String(localized: "US", bundle: menus)
        case "GB": String(localized: "UK", bundle: menus)
        default: locale.localizedString(forRegionCode: region) ?? region
        }
        return String(localized: "\(name) (\(short))", bundle: menus)
    }

    /// iOS leaves out "Mandarin", which Apple's Translate app has.
    private static func chinese(_ code: String, in locale: Locale) -> String {
        let menus = Bundle.forInterface(in: locale)
        return code == "zh-Hant"
            ? String(localized: "Chinese (Mandarin, Traditional)", bundle: menus)
            : String(localized: "Chinese (Mandarin, Simplified)", bundle: menus)
    }

    /// Languages Apple always names with their region.
    private static let named: Set = ["en", "es", "pt"]

    private static func isUsual(_ region: String, for code: String) -> Bool {
        // Apple's Arabic has a region, but it's the only one.
        code == "ar" || SupportedLanguage.match(code)?.ocrCode.hasSuffix("-\(region)") == true
            || Locale.Language(identifier: Locale.Language(identifier: code).maximalIdentifier).region?.identifier == region
    }

    /// Every variant this iPhone can translate that the app knows, by name.
    static func supported() async -> [AppleLanguage] {
        let known = Set(SupportedLanguage.all.map(\.code))
        var seen = Set<String>()
        let found = await LanguageAvailability().supportedLanguages
            .map(AppleLanguage.init)
            .filter { known.contains($0.code) && seen.insert($0.id).inserted }
        return sorted(found.isEmpty ? fallback : found)
    }

    /// For when iOS doesn't answer.
    static let fallback = sorted(SupportedLanguage.all.map { AppleLanguage(id: $0.ocrCode) } + [AppleLanguage(id: "en-GB")])

    private static func sorted(_ languages: [AppleLanguage]) -> [AppleLanguage] {
        languages.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The variant to use for a plain code: the one that's downloaded, else the
    /// one for the user's region, else the one Apple takes for the plain code.
    static func best(
        for code: String,
        among languages: [AppleLanguage],
        downloaded: Set<String>,
        preferred: [String] = Locale.preferredLanguages
    ) -> AppleLanguage? {
        let all = languages.filter { $0.code == code }
        let ready = all.filter { downloaded.contains($0.id) }
        let choices = ready.isEmpty ? all : ready
        let wanted = preferred.map { AppleLanguage(Locale.Language(identifier: $0)).id }
            + [AppleLanguage(Locale.Language(identifier: code)).id]
        for id in wanted {
            if let match = choices.first(where: { $0.id == id }) { return match }
        }
        return choices.first
    }

    /// The variant to offer or add for a source language.
    static func bestSource(for code: String, target: String) async -> String {
        let languages = await supported()
        var downloaded = Set<String>()
        for language in languages where language.code == code {
            if await AppleTranslationService.isInstalled(source: language.id, target: target) { downloaded.insert(language.id) }
        }
        return best(for: code, among: languages, downloaded: downloaded)?.id ?? code
    }
}

extension Locale {
    /// The language TapGloss's menus are in, which can differ from the iPhone's.
    static let ofInterface = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
}

private extension Bundle {
    /// The menus' translations in this language.
    static func forInterface(in locale: Locale) -> Bundle {
        Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: [locale.identifier(.bcp47)])
            .first.flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }
            .flatMap(Bundle.init(path:)) ?? .main
    }
}
