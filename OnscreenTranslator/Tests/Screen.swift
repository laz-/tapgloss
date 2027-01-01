import UIKit
@testable import OnscreenTranslator

/// A made-up screen, drawn with the system font.
final class Screen {
    static let page = CGSize(width: 1206, height: 1500)

    private let renderer: UIGraphicsImageRenderer
    private var steps: [(CGContext) -> Void] = []
    private var lines: [(text: String, rect: CGRect)] = []
    private(set) lazy var image: CGImage = renderer.image { context in
        self.steps.forEach { $0(context.cgContext) }
    }.cgImage!

    init(background: UIColor) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        renderer = UIGraphicsImageRenderer(size: Self.page, format: format)
        steps.append { context in
            background.setFill()
            context.fill(CGRect(origin: .zero, size: Self.page))
        }
    }

    static func width(_ text: String, size: CGFloat, bold: Bool) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)]).width
    }

    func card(_ rect: CGRect, _ color: UIColor, radius: CGFloat = 36) {
        steps.append { _ in
            color.setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
        }
    }

    /// A black shape with a soft shadow, like the Dynamic Island.
    func shadow(_ rect: CGRect) {
        steps.append { context in
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: 20), blur: 90, color: UIColor(white: 0, alpha: 0.15).cgColor)
            UIColor.black.setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: 45).fill()
            context.restoreGState()
        }
    }

    func outline(_ path: UIBezierPath, width: CGFloat = 9) {
        steps.append { _ in
            UIColor.white.setFill()
            path.fill()
            UIColor.black.setStroke()
            path.lineWidth = width
            path.stroke()
        }
    }

    func paragraph(_ lines: [String], x: CGFloat, y: CGFloat, size: CGFloat, color: UIColor = .black) {
        for (row, line) in lines.enumerated() {
            text(line, x: x, y: y + CGFloat(row) * size * 1.5, size: size, color: color)
        }
    }

    /// Wraps like a web page: between words, or anywhere in a word when
    /// `splitsWords`, as is common for Korean.
    static func wrap(_ text: String, width: CGFloat, size: CGFloat, splitsWords: Bool) -> [String] {
        // Punctuation never starts a line, so it stays with the letter before.
        let pattern = splitsWords ? #"[\p{Hangul}][.,?!]*|[^\p{Hangul}\s]+|\s"# : #"\S+|\s"#
        let matches = try! NSRegularExpression(pattern: pattern)
            .matches(in: text, range: NSRange(text.startIndex..., in: text))
        var wrapped = [""]
        for match in matches {
            let part = String(text[Range(match.range, in: text)!])
            let line = wrapped[wrapped.count - 1]
            if !line.isEmpty, part != " ", Self.width(line + part, size: size, bold: false) > width {
                wrapped[wrapped.count - 1] = line.trimmingCharacters(in: .whitespaces)
                wrapped.append(part)
            } else if !(line.isEmpty && part == " ") {
                wrapped[wrapped.count - 1] += part
            }
        }
        return wrapped
    }

    func noise(_ rect: CGRect) {
        steps.append { context in
            var random = SeededRandom(seed: 7)
            for y in stride(from: rect.minY, to: rect.maxY, by: 12) {
                for x in stride(from: rect.minX, to: rect.maxX, by: 12) {
                    UIColor(hue: .random(in: 0.3...0.6, using: &random), saturation: 0.7,
                            brightness: .random(in: 0.1...0.5, using: &random), alpha: 1).setFill()
                    context.fill(CGRect(x: x, y: y, width: 12, height: 12))
                }
            }
        }
    }

    func text(
        _ text: String, x: CGFloat? = nil, center: CGFloat? = nil, right: CGFloat? = nil,
        y: CGFloat, size: CGFloat, bold: Bool = false, color: UIColor = .black
    ) {
        let font = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        let measured = (text as NSString).size(withAttributes: [.font: font])
        let x = x ?? center.map { $0 - measured.width / 2 } ?? right! - measured.width
        lines.append((text, CGRect(origin: CGPoint(x: x, y: y), size: measured)))
        steps.append { _ in
            (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color])
        }
    }

    /// What a perfect reader would find.
    func recognized() -> [RecognizedTextBox] {
        let bitmap = ScreenBitmap(image)!
        return ParagraphMerger.merge(
            lines.map { bitmap.measure($0.text, in: $0.rect) }, confidences: lines.map { _ in 1 }
        )
    }
}

/// The same numbers on every run.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
