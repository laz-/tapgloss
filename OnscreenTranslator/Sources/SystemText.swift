import CoreText
import UIKit

/// Measures and breaks text set in the system font.
enum SystemText {
    static func font(size: CGFloat, bold: Bool) -> CTFont {
        UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular) as CTFont
    }

    static func attributed(_ text: String, size: CGFloat, bold: Bool, color: CGColor? = nil) -> CFAttributedString {
        var attributes: [CFString: Any] = [kCTFontAttributeName: font(size: size, bold: bold)]
        if let color { attributes[kCTForegroundColorAttributeName] = color }
        return CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
    }

    /// Box around the drawn letters, relative to the baseline (y points up).
    static func bounds(_ text: String, size: CGFloat, bold: Bool) -> CGRect {
        bounds(of: CTLineCreateWithAttributedString(attributed(text, size: size, bold: bold)))
    }

    static func bounds(of line: CTLine) -> CGRect {
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return bounds.isNull || bounds.isInfinite ? .zero : bounds
    }

    /// The size at which `text` would fill `ink`. Width and height each give an
    /// answer. They disagree when a letter was misread, or when Vision returned
    /// several rows as one piece.
    static func estimate(_ text: String, ink: CGRect, bold: Bool) -> (size: CGFloat, rows: Int) {
        let natural = bounds(text, size: 100, bold: bold)
        guard natural.width > 1, natural.height > 1 else { return (max(8, ink.height), 1) }
        let byWidth = ink.width / natural.width * 100
        let byHeight = ink.height / natural.height * 100
        let ratio = byHeight / byWidth
        if ratio > 2.5 {
            return (max(6, (byWidth * byHeight).squareRoot()), Int(ratio.squareRoot().rounded()))
        }
        let size = (0.8...1.25).contains(ratio) ? (byWidth + byHeight) / 2 : min(byWidth, byHeight)
        return (max(6, size), 1)
    }

    /// Breaks `text` into lines no wider than `width`. `splitsWord` is true when
    /// a single word is too long for that.
    static func breakLines(
        _ text: String, size: CGFloat, bold: Bool, width: CGFloat, color: CGColor? = nil
    ) -> (lines: [CTLine], splitsWord: Bool) {
        let attributed = attributed(text, size: size, bold: bold, color: color)
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        let characters = text as NSString
        var lines: [CTLine] = []
        var splitsWord = false
        var start = 0
        while start < characters.length {
            // Half a pixel of slack, so rounding can't push out a word that fits.
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(width) + 0.5))
            let end = min(characters.length, start + count)
            if end < characters.length,
               isSpacedLetter(characters.character(at: end - 1)), isSpacedLetter(characters.character(at: end)) {
                splitsWord = true
            }
            lines.append(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: end - start)))
            start = end
        }
        return (lines, splitsWord)
    }

    /// A letter from a script that puts spaces between words.
    private static func isSpacedLetter(_ unit: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return CharacterSet.letters.contains(scalar) && !isUnspaced(scalar)
    }

    /// Chinese, Japanese, Thai, Lao, Burmese and Khmer, which run words together.
    static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF,
             0x3000...0x30FF, 0x3400...0x9FFF, 0xFF00...0xFFEF, 0x20000...0x2A6DF: return true
        default: return false
        }
    }
}
