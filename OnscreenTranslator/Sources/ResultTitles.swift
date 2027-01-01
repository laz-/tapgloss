/// "Translated" and "Original" in the language the screen was translated into.
struct ResultTitles: Equatable {
    let translated: String
    let original: String

    static func forLanguage(_ code: String) -> ResultTitles {
        SupportedLanguage.match(code).flatMap { all[$0.code] } ?? english
    }

    private static let english = ResultTitles(translated: "Translated", original: "Original")

    static let all: [String: ResultTitles] = [
        "ar": .init(translated: "مترجم", original: "الأصل"),
        "zh-Hans": .init(translated: "译文", original: "原文"),
        "zh-Hant": .init(translated: "譯文", original: "原文"),
        "nl": .init(translated: "Vertaald", original: "Origineel"),
        "en": english,
        "fr": .init(translated: "Traduit", original: "Original"),
        "de": .init(translated: "Übersetzt", original: "Original"),
        "hi": .init(translated: "अनुवादित", original: "मूल"),
        "id": .init(translated: "Terjemahan", original: "Asli"),
        "it": .init(translated: "Tradotto", original: "Originale"),
        "ja": .init(translated: "翻訳", original: "原文"),
        "ko": .init(translated: "번역", original: "원문"),
        "pl": .init(translated: "Przetłumaczone", original: "Oryginał"),
        "pt": .init(translated: "Traduzido", original: "Original"),
        "ru": .init(translated: "Перевод", original: "Оригинал"),
        "es": .init(translated: "Traducido", original: "Original"),
        "th": .init(translated: "คำแปล", original: "ต้นฉบับ"),
        "tr": .init(translated: "Çeviri", original: "Orijinal"),
        "uk": .init(translated: "Переклад", original: "Оригінал"),
        "vi": .init(translated: "Bản dịch", original: "Bản gốc")
    ]
}
