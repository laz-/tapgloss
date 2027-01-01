import Foundation

/// Korean puts spaces between words, but web pages and comics often wrap it in
/// the middle of one. "유|닉스" (Unix) must become one word again, while
/// "맥과|아이폰" needs its space back. Nothing on the screen marks the
/// difference, so this goes by the letters around the break. When unsure it
/// leaves the space out: a missing space rarely changes a translation, but a
/// split word does ("유 닉스" came back as "Nicks").
enum KoreanLineJoiner {
    /// Endings and particles that can't start a word, so they belong to the
    /// word before.
    private static let wordEndings: Set<String> = [
        "다", "요", "죠", "까", "은", "는", "이", "가", "을", "를", "에", "의", "도", "와", "과", "로", "서", "고", "며",
        "면", "지", "만", "니다", "습니다", "입니다", "합니다", "세요", "에서", "으로", "부터", "까지", "했다", "었다",
        "았다", "네요", "어요", "아요"
    ]
    /// One-letter words.
    private static let shortWords = Set("그두세네몇첫새각때수것및또더안못잘왜꼭할될된볼줄본매총약즉십분")
    /// Letters that finished words usually end with.
    private static let finalLetters = Set("은는이가을를에의도와과로서고며면지만한할된될인던게히다요죠까써부터해려나랑운데")

    static func isHangul(_ character: Character?) -> Bool {
        guard let scalar = character?.unicodeScalars.first else { return false }
        return (0xAC00...0xD7AF).contains(scalar.value)
    }

    /// Whether the two lines need a space between them.
    static func needsSpace(between line: String, and next: String) -> Bool {
        guard isHangul(next.first) else { return true }
        let after = String(next.prefix { isHangul($0) })
        guard let last = line.last, isHangul(last) else {
            // "macOS|를": a particle after a foreign word.
            return !(line.last?.isLetter == true && wordEndings.contains(after))
        }
        if wordEndings.contains(after) { return false }
        let before = line.split(separator: " ").last ?? ""
        return before.count == 1 ? shortWords.contains(last) : finalLetters.contains(last)
    }

    /// Whether the text only wraps between words: some line had room for the
    /// next letter and left it empty.
    static func wrapsBetweenWords(_ lines: [TextLine]) -> Bool {
        let width = lines.map(\.ink.width).max() ?? 0
        return zip(lines, lines.dropFirst()).contains { line, next in
            isHangul(next.text.first) && width - line.ink.width > line.fontSize * 1.3
        }
    }
}
