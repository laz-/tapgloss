import CoreGraphics
import Foundation

/// Puts the lines of a wrapped paragraph back together, so they are translated
/// as one piece. Separate items, such as headings and menu rows, stay apart.
enum ParagraphMerger {
    static func merge(_ lines: [TextLine], confidences: [Float]) -> [RecognizedTextBox] {
        let order = lines.indices
            .filter { index in !lines.contains { isReading(lines[index], of: $0) } }
            .sorted { lines[$0].ink.minY < lines[$1].ink.minY }
        var groups: [(lines: [TextLine], confidence: Float)] = []
        for index in order {
            let line = lines[index]
            // The nearest group above in the same column. Others may sit
            // between them in reading order on a page with several columns.
            let above = groups.lastIndex { group in
                let rect = group.lines.map(\.ink).reduce(CGRect.null) { $0.union($1) }
                let overlap = min(rect.maxX, line.ink.maxX) - max(rect.minX, line.ink.minX)
                return overlap >= min(rect.width, line.ink.width) * 0.5
            }
            if let above, continues(groups[above].lines, with: line) {
                groups[above].lines.append(line)
                groups[above].confidence = min(groups[above].confidence, confidences[index])
            } else {
                groups.append(([line], confidences[index]))
            }
        }
        return groups.map { RecognizedTextBox(lines: $0.lines, confidence: $0.confidence) }
    }

    static func continues(_ paragraph: [TextLine], with next: TextLine) -> Bool {
        guard let last = paragraph.last, looksAlike(last, next) else { return false }
        let size = (last.fontSize + next.fontSize) / 2

        // Spacing. Rows of a list are further apart than lines of a paragraph.
        if last.rows == 1, next.rows == 1 {
            let pitch = next.baseline - last.baseline
            guard pitch > size * 0.8, pitch <= size * 1.9 else { return false }
            if paragraph.count > 1 {
                let previous = last.baseline - paragraph[paragraph.count - 2].baseline
                guard abs(pitch - previous) <= size * 0.3 else { return false }
            }
        } else {
            let gap = next.ink.minY - last.ink.maxY
            guard gap >= -size * 0.5, gap <= size * 0.9 else { return false }
        }

        let sameLeft = abs(last.ink.minX - next.ink.minX) <= size * 0.6
        let sameCenter = abs(last.ink.midX - next.ink.midX) <= size * 0.4
        // Arabic and Hebrew lines start at the right.
        let sameRight = isRightToLeft(next.text) && abs(last.ink.maxX - next.ink.maxX) <= size * 0.6
        guard sameLeft || sameCenter || sameRight else { return false }

        // Prices, times and numbered or bulleted items stand on their own.
        if endsSentence(last, number: next) { return true }
        guard !isAmount(last.text), !isAmount(next.text),
              next.text.range(of: #"^([•·・●▪◦*–-]\s*|\d{1,2}[.)]\s)"#, options: .regularExpression) == nil
        else { return false }

        let scripts = [last, next].map { LanguageDetector.dominantScript(of: $0.text) }.map(Self.family)
        if scripts[0] != scripts[1],
           !LanguageDetector.containsMultipleScripts(last.text),
           !LanguageDetector.containsMultipleScripts(next.text),
           !isForeignPhrase(last, next, in: paragraph) {
            return false
        }
        return last.rows > 1 || next.rows > 1 || isWrapped(last, next, paragraph: paragraph)
    }

    /// A line of Latin inside a paragraph in another script, such as a long
    /// product name: "다른 컴퓨터에서도 | SDK(Software Development Kit) | 환경을". The
    /// sentence must still be going, so that a paragraph and its English
    /// version below stay apart, and so does an English heading.
    private static func isForeignPhrase(_ last: TextLine, _ next: TextLine, in paragraph: [TextLine]) -> Bool {
        guard let end = last.text.last, !".!?。！？:：".contains(end) else { return false }
        let isLatin = [last, next].map { LanguageDetector.dominantScript(of: $0.text) == .latin }
        if isLatin == [false, true] { return paragraph.count > 1 || last.ink.width >= last.fontSize * 12 }
        // Going back to the script that the paragraph started in.
        return isLatin == [true, false]
            && paragraph.contains { family(LanguageDetector.dominantScript(of: $0.text))
                == family(LanguageDetector.dominantScript(of: next.text)) }
    }

    /// Same size, weight and colors, as far as they could be measured.
    private static func looksAlike(_ a: TextLine, _ b: TextLine) -> Bool {
        // Sizes are measured against the system font, and another font can fit
        // that differently for Latin than for Korean or Japanese.
        let scripts = [a, b].map { family(LanguageDetector.dominantScript(of: $0.text)) }
        let isMixed = scripts[0] != scripts[1]
            || [a, b].contains { LanguageDetector.containsMultipleScripts($0.text) }
        guard min(a.fontSize, b.fontSize) >= max(a.fontSize, b.fontSize) * (isMixed ? 0.7 : 0.8) else { return false }
        guard a.isFlat, b.isFlat else { return true }
        return a.isBold == b.isBold
            && a.foreground.distance(to: b.foreground) <= 48
            && a.background.distance(to: b.background) <= ScreenBitmap.tolerance
    }

    /// A line only wraps when the next word didn't fit on it.
    private static func isWrapped(_ last: TextLine, _ next: TextLine, paragraph: [TextLine]) -> Bool {
        guard let first = next.text.unicodeScalars.first, let end = last.text.unicodeScalars.last else { return false }
        let size = next.fontSize
        let blockWidth = (paragraph + [next]).map(\.ink.width).max() ?? 0
        let spare = blockWidth - last.ink.width

        // Japanese and Chinese may wrap early to keep a phrase together.
        if SystemText.isUnspaced(first) { return spare <= size * 4 }

        let word = next.text.prefix { !$0.isWhitespace }
        let needed = SystemText.bounds(String(word), size: size, bold: next.isBold).width + size * 0.75
        guard spare <= needed else { return false }
        // Two short capitalized lines are more likely two labels.
        if CharacterSet.uppercaseLetters.contains(first), CharacterSet.letters.contains(end) {
            return last.ink.width >= size * 12 || endsOpen(last.text)
        }
        return true
    }

    /// "The bridge was finished in | 1897." A price below a name has no full
    /// stop, and a name is rarely this long.
    private static func endsSentence(_ last: TextLine, number next: TextLine) -> Bool {
        guard isAmount(next.text), !isAmount(last.text), let end = next.text.last, ".!?。！？".contains(end),
              let before = last.text.last, !".!?。！？:：".contains(before) else { return false }
        return last.ink.width >= last.fontSize * 12 && last.ink.width > next.ink.width
    }

    /// Words that can't end a label, so the next line goes on even if it starts
    /// with a capital: "Nos vemos en | Madrid".
    private static let openWords: Set<String> = [
        "a", "al", "an", "and", "at", "au", "aux", "auf", "aus", "avec", "bei", "by", "com", "con", "da", "das", "de",
        "dein", "deine", "del", "dem", "den", "der", "des", "di", "die", "do", "du", "durch", "e", "ein", "eine", "einem",
        "einen", "einer", "el", "em", "en", "et", "for", "from", "für", "il", "im", "in", "la", "las", "le", "les", "los",
        "mein", "meine", "mit", "nach", "no", "o", "oder", "of", "on", "or", "ou", "para", "per", "por", "pour", "sur",
        "the", "to", "u", "um", "un", "una", "und", "une", "van", "voor", "vom", "von", "with", "y", "zu", "zum", "zur"
    ]

    private static func endsOpen(_ text: String) -> Bool {
        guard let word = text.split(whereSeparator: \.isWhitespace).last else { return false }
        return word.last == "," || openWords.contains(String(word))
    }

    private static func isRightToLeft(_ text: String) -> Bool {
        [.arabic, .hebrew].contains(LanguageDetector.dominantScript(of: text))
    }

    /// Furigana: small kana right above the kanji it spells out. Translated on
    /// its own it would say the same word twice.
    private static func isReading(_ small: TextLine, of line: TextLine) -> Bool {
        small.fontSize <= line.fontSize * 0.62
            && small.text.unicodeScalars.allSatisfy { (0x3040...0x30FF).contains($0.value) || $0 == " " }
            && line.text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
            && small.ink.maxY <= line.ink.minY + line.fontSize * 0.2
            && line.ink.minY - small.ink.maxY <= small.fontSize * 0.6
            && small.ink.minX >= line.ink.minX - small.fontSize && small.ink.maxX <= line.ink.maxX + small.fontSize
    }

    private static func isAmount(_ text: String) -> Bool {
        LanguageDetector.shouldSkipTranslation(text)
            || (!LanguageDetector.hasEnoughLetters(text) && text.contains(where: \.isNumber))
    }

    private static func family(_ script: LanguageDetector.Script) -> LanguageDetector.Script {
        script == .hiragana || script == .katakana || script == .mixed ? .han : script
    }

    /// One string for the translator. Line breaks would make it translate each
    /// line separately.
    static func join(_ lines: [TextLine]) -> String {
        let keepsKoreanWords = KoreanLineJoiner.wrapsBetweenWords(lines)
        return lines.map(\.text).reduce(into: "") { result, text in
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let end = result.unicodeScalars.last, let start = text.unicodeScalars.first {
                let isHyphenated = endsInHyphen(result) && CharacterSet.letters.contains(start)
                    && !["und", "oder", "y", "e", "o", "ou", "and", "or"].contains(String(text.prefix { $0.isLetter }))
                if isHyphenated, splitsWord(before: text) { result.removeLast() }
                let splitsKoreanWord = !keepsKoreanWords && KoreanLineJoiner.isHangul(text.first)
                    && !KoreanLineJoiner.needsSpace(between: result, and: text)
                if !isHyphenated, !splitsKoreanWord, !SystemText.isUnspaced(end), !SystemText.isUnspaced(start) {
                    result += " "
                }
            }
            result += text
        }
    }

    private static func endsInHyphen(_ text: String) -> Bool {
        guard let last = text.last, "-‐\u{AD}".contains(last) else { return false } // Not translated
        return text.dropLast().last?.isLetter == true
    }

    /// Whether the hyphen is only there because of the wrap ("desa-|rrollo").
    /// It belongs to the word in "Nord-|Süd" and "peut-|être".
    private static func splitsWord(before next: String) -> Bool {
        guard next.first?.isLowercase == true else { return false }
        return !["être", "il", "ils", "elle", "elles", "vous", "nous", "je", "moi", "toi", "lui", "là", "même", "mêmes"]
            .contains(String(next.prefix { $0.isLetter }))
    }
}
