import Foundation
import NaturalLanguage

/// Spots a screen in a language that isn't turned on, so the app can offer it.
/// It only answers when most of the text is clearly in one language: a missed
/// offer costs little, and a wrong one is a nuisance.
enum LanguageFinder {
    static func languageToOffer(in texts: [String], settings: AppSettings) -> SupportedLanguage? {
        guard !settings.sourceLanguages.isEmpty else { return nil }
        let known = Set((settings.sourceLanguages + settings.understoodLanguages).map(LanguageDetector.baseCode))
        guard let code = mainLanguage(of: texts),
              !known.contains(LanguageDetector.baseCode(code)),
              let language = SupportedLanguage.all.first(where: { $0.code == code }),
              !settings.declinedLanguages.contains(language.code) else { return nil }
        // Without kana or much text, Chinese and Japanese look alike.
        if code.hasPrefix("zh"), known.contains("ja") { return nil }
        return language
    }

    /// The language of at least half of the letters, if it is certain.
    static func mainLanguage(of texts: [String]) -> String? {
        let words = texts.filter { !LanguageDetector.shouldSkipTranslation($0) }.joined(separator: "\n")
        var counts: [LanguageDetector.Script: Int] = [:]
        for scalar in words.unicodeScalars where CharacterSet.letters.contains(scalar) {
            counts[LanguageDetector.scriptOf(scalar), default: 0] += 1
        }
        let total = counts.values.reduce(0, +)
        let kana = counts[.hiragana, default: 0] + counts[.katakana, default: 0]
        let east = kana + counts[.han, default: 0]

        func isMain(_ count: Int, atLeast minimum: Int) -> Bool { count >= minimum && count * 2 >= total }

        if isMain(east, atLeast: 6) {
            if kana >= 3, kana * 10 >= east { return "ja" }
            return kana == 0 ? classified(words, among: ["zh-Hans", "zh-Hant"]) : nil
        }
        if isMain(counts[.hangul, default: 0], atLeast: 6) { return "ko" }
        if isMain(counts[.thai, default: 0], atLeast: 10) { return "th" }
        if isMain(counts[.devanagari, default: 0], atLeast: 10) { return classified(words, among: ["hi"]) }
        if isMain(counts[.arabic, default: 0], atLeast: 10) { return classified(words, among: ["ar"]) }
        if isMain(counts[.cyrillic, default: 0], atLeast: 15) { return classified(words, among: ["ru", "uk"]) }
        if isMain(counts[.latin, default: 0], atLeast: 25) {
            let latin = SupportedLanguage.all.map(\.code).filter {
                LanguageDetector.expectedScript(forLanguageCode: $0) == .latin
            }
            return classified(words, among: latin)
        }
        return nil
    }

    /// Compares against every language, not only `codes`, so that Swedish
    /// isn't taken for Dutch.
    private static func classified(_ text: String, among codes: [String]) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value >= 0.85,
              codes.contains(best.key.rawValue) else { return nil }
        return best.key.rawValue
    }
}
