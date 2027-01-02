import Foundation
import CoreGraphics

/// One line of text and how it looks on the screenshot. Rects start top left.
struct TextLine: Codable, Sendable {
    let text: String
    /// Where Vision found it.
    let rect: CGRect
    /// Tight box around the letters.
    let ink: CGRect
    /// Y position the letters stand on (the first row's, if there are several).
    let baseline: CGFloat
    let fontSize: CGFloat
    /// More than 1 when Vision returned several rows as one piece.
    let rows: Int
    let isBold: Bool
    let foreground: RGB
    let background: RGB
    /// False on photos and busy pictures, where only the colors were measured.
    let isFlat: Bool
}

extension TextLine {
    /// For text whose shape can't be measured: guess from Vision's box.
    init(
        unmeasured text: String,
        rect: CGRect,
        foreground: RGB = RGB(r: 0, g: 0, b: 0),
        background: RGB = RGB(r: 255, g: 255, b: 255)
    ) {
        let estimate = SystemText.estimate(text, ink: rect.insetBy(dx: 0, dy: rect.height * 0.12), bold: false)
        self.init(
            text: text,
            rect: rect,
            ink: rect,
            baseline: estimate.rows > 1 ? rect.minY + estimate.size : rect.maxY - rect.height * 0.25,
            fontSize: estimate.size,
            rows: estimate.rows,
            isBold: false,
            foreground: foreground,
            background: background,
            isFlat: false
        )
    }
}

/// A piece of text that is translated as a whole: a label, or a paragraph.
struct RecognizedTextBox: Identifiable, Codable, Sendable {
    let id: UUID
    let text: String
    let confidence: Float
    let rect: CGRect
    /// Empty until the screenshot's pixels have been measured.
    let lines: [TextLine]

    init(id: UUID = UUID(), text: String, confidence: Float, rect: CGRect, lines: [TextLine] = []) {
        self.id = id
        self.text = text
        self.confidence = confidence
        self.rect = rect
        self.lines = lines
    }

    init(lines: [TextLine], confidence: Float) {
        self.init(
            text: ParagraphMerger.join(lines),
            confidence: confidence,
            rect: lines.map(\.ink).reduce(CGRect.null) { $0.union($1) },
            lines: lines
        )
    }
}

struct TranslationRecord: Identifiable, Codable, Sendable {
    let id: UUID
    let createdAt: Date
    let targetLanguage: String
    let sourceImageName: String
    let outputImageName: String
    let recognizedCount: Int
    /// App that was in front when the screenshot was taken (supplied by the
    /// Shortcut; nil for older records and for manual in-app runs).
    let sourceApp: String?
    /// e.g. "KO→EN": detected source language and the target language.
    let languagePair: String?
    /// Screen text in reading order, after and before translation (nil for
    /// older records).
    let translatedText: String?
    let originalText: String?

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        targetLanguage: String,
        sourceImageName: String,
        outputImageName: String,
        recognizedCount: Int,
        sourceApp: String? = nil,
        languagePair: String? = nil,
        translatedText: String? = nil,
        originalText: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.targetLanguage = targetLanguage
        self.sourceImageName = sourceImageName
        self.outputImageName = outputImageName
        self.recognizedCount = recognizedCount
        self.sourceApp = sourceApp
        self.languagePair = languagePair
        self.translatedText = translatedText
        self.originalText = originalText
    }
}

enum TranslationError: LocalizedError, CustomLocalizedStringResourceConvertible {
    case missingImage
    case unreadableImage
    case noTextFound
    case nothingToTranslate
    /// The screen is in a language (this code) that isn't turned on.
    case languageOff(String)
    case renderingFailed
    case appleLanguageUnavailable(String)
    case timedOut(Double)
    case requestFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingImage:
            String(localized: "No screenshot was provided.")
        case .unreadableImage:
            String(localized: "The screenshot could not be decoded.")
        case .noTextFound:
            String(localized: "No readable text was found in the screenshot.")
        case .nothingToTranslate:
            String(localized: "Nothing to translate here. If that's wrong, check that the language is on under Translate from in TapGloss settings.")
        case .languageOff(let code):
            String(localized: "This looks like \(AppleLanguage.nameInSentence(for: code)). Turn it on under Translate from in TapGloss settings.")
        case .renderingFailed:
            String(localized: "The translated image could not be drawn.")
        case .appleLanguageUnavailable(let message):
            message
        case .timedOut(let seconds):
            String(localized: "Translation timed out after \(Int(seconds)) seconds.")
        case .requestFailed(let message):
            message
        }
    }

    /// Shortcuts shows this text. Without it, it only says "unknown error".
    var localizedStringResource: LocalizedStringResource {
        "\(errorDescription ?? String(localized: "Translation failed."))"
    }
}
