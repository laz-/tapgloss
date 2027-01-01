import XCTest
import UIKit
import Translation
@testable import OnscreenTranslator

@MainActor
final class TranslationPipelineTests: XCTestCase {
    /// Probe which Apple Translation language pairs are usable on the current
    /// host (simulator or device). Helpful for diagnosing why a real translation
    /// run is skipped.
    func testAppleLanguageAvailabilityProbe() async throws {
        let availability = Translation.LanguageAvailability()
        let pairs: [(String, String)] = [
            ("th", "zh-Hans"),
            ("en", "zh-Hans"),
            ("zh-Hans", "en"),
            ("es", "en"),
            ("ja", "en"),
            ("fr", "en")
        ]
        var lines: [String] = []
        for (s, t) in pairs {
            let status = await availability.status(
                from: Locale.Language(identifier: s),
                to: Locale.Language(identifier: t)
            )
            lines.append("\(s) -> \(t): \(status)")
        }
        let report = lines.joined(separator: "\n")
        print("APPLE_AVAILABILITY:\n\(report)")
        let attachment = XCTAttachment(string: report)
        attachment.name = "apple-language-availability.txt"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Translations like the ones a phone gives for the sample menu.
    func testMenuKeepsItsPricesAndLayout() async throws {
        let result = try await translateSample("SampleMenu", from: "ja", translations: [
            "本日のメニュー": "Today's menu",
            "駅前の小さな喫茶店です。ごゆっくりどうぞ。": "It is a small coffee shop in front of the station. Please take your time.",
            "朝のセット": "Morning set",
            "午前十一時まで、お飲み物にトーストとゆで卵が付きます。": "Until 11 a.m., drinks come with toast and boiled eggs.",
            "ブレンドコーヒー": "Blended coffee",
            "苦みが少なく、飲みやすい味": "Less bitterness, easy to drink taste",
            "厚切りバタートースト": "Thick-cut butter toast",
            "はちみつを無料で追加できます": "You can add honey for free",
            "いちごのケーキ": "Strawberry cake",
            "数に限りがあります": "The number is limited"
        ])

        for price in ["480", "420", "620"] {
            let box = try XCTUnwrap(result.boxes.first { $0.text.contains(price) }, "\(price) was not read")
            XCTAssertLessThanOrEqual(
                try largestDifference(result.source, result.rendered, in: box.rect.insetBy(dx: -12, dy: -12)), 3,
                "\(box.text) was drawn over"
            )
        }
        try assertUnchanged(result, [
            "the coffee picture": CGRect(x: 66, y: 879, width: 204, height: 204),
            "the space under the dark card": CGRect(x: 66, y: 810, width: 1074, height: 66),
            "the line under the first item": CGRect(x: 66, y: 1122, width: 1074, height: 20)
        ])

        try await assertStyleKept(result, of: "本日のメニュー", in: "Today's menu", bold: true)
        try await assertStyleKept(result, of: "朝のセット", in: "Morning set", bold: true)
        try await assertStyleKept(result, of: "ブレンドコーヒー", in: "Blended coffee", bold: true)
        try await assertStyleKept(result, of: "はちみつを無料で追加できます", in: "You can add honey for free", bold: false)
    }

    func testTrailGuideKeepsItsParagraphsAndHeadings() async throws {
        let intro = "Un paseo tranquilo entre pinos, con bancos para descansar y una vista del valle al final."
        let bus = "El autobús sale de la plaza cada treinta minutos. El último vuelve a las ocho."
        let result = try await translateSample("SampleTrail", from: "es", translations: [
            "El sendero del lago": "The lake trail",
            intro: "A quiet walk among pine trees, with benches to rest and a view of the valley at the end.",
            "Distancia": "Distance", "6 kilómetros": "6 kilometers",
            "Duración": "Duration", "Dos horas": "Two hours",
            "Dificultad": "Difficulty", "Fácil": "Easy",
            "Antes de salir": "Before leaving",
            "Lleva agua y una chaqueta. Por la tarde hace frío, incluso en verano.":
                "Bring water and a jacket. In the afternoon it's cold, even in summer.",
            "Cómo llegar": "How to get there",
            bus: "The bus leaves the square every thirty minutes. The last one comes back at eight."
        ])

        try assertUnchanged(result, [
            "the picture": CGRect(x: 66, y: 222, width: 1074, height: 570),
            "the line under the first row": CGRect(x: 66, y: 1312, width: 1074, height: 12),
            "the space under the yellow card": CGRect(x: 66, y: 2000, width: 1074, height: 50)
        ])
        try await assertStyleKept(result, of: "El sendero del lago", in: "The lake trail", bold: true)
        try await assertStyleKept(result, of: "Antes de salir", in: "Before leaving", bold: true)
        try await assertStyleKept(result, of: "Distancia", in: "Distance", bold: false)
        try await assertStyleKept(result, of: "Fácil", in: "Easy", bold: true, alignedRight: true)
        try await assertStyleKept(result, of: "6 kilómetros", in: "6 kilometers", bold: true, alignedRight: true)
    }

    func testUnchangedTextIsNotCoveredUp() throws {
        let source = try picture(size: CGSize(width: 400, height: 120), lines: [("480円", CGPoint(x: 40, y: 40))])
        let box = RecognizedTextBox(text: "480円", confidence: 1, rect: CGRect(x: 38, y: 38, width: 110, height: 45))
        for translation in ["480円", "", " "] {
            let rendered = try ScreenshotRenderer().render(source: source, boxes: [box], translations: [translation])
            XCTAssertEqual(try largestDifference(source, rendered, in: CGRect(x: 0, y: 0, width: 400, height: 120)), 0)
        }
    }

    func testVeryLongTranslationStaysInItsSpace() throws {
        let source = try picture(size: CGSize(width: 500, height: 200), lines: [
            ("短い", CGPoint(x: 40, y: 40)), ("次の行", CGPoint(x: 40, y: 110))
        ])
        let boxes = [
            RecognizedTextBox(text: "短い", confidence: 1, rect: CGRect(x: 38, y: 38, width: 75, height: 45)),
            RecognizedTextBox(text: "次の行", confidence: 1, rect: CGRect(x: 38, y: 108, width: 110, height: 45))
        ]
        let long = Array(repeating: "considerably longer than before", count: 4).joined(separator: " ")
        let rendered = try ScreenshotRenderer().render(source: source, boxes: boxes, translations: [long, "次の行"])
        XCTAssertGreaterThan(try largestDifference(source, rendered, in: CGRect(x: 40, y: 40, width: 400, height: 40)), 100)
        XCTAssertEqual(try largestDifference(source, rendered, in: CGRect(x: 0, y: 110, width: 500, height: 90)), 0)
    }

    // MARK: - LanguageDetector unit tests

    func testLanguageDetectorSkipsNumericsAndHandles() {
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("฿164"))
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("123,456"))
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("50%"))
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("ล 72"))
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("A12"))
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("https://example.com/path"))
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("user@example.com"))
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("#hashtag"))
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("@handle"))
        XCTAssertFalse(LanguageDetector.shouldSkipTranslation("@cosmeベストコスメアワード2025"))
        XCTAssertFalse(LanguageDetector.shouldSkipTranslation("Hello world"))
        XCTAssertFalse(LanguageDetector.shouldSkipTranslation("สวัสดี"))
        XCTAssertFalse(LanguageDetector.shouldSkipTranslation("ห้อง 2"))
        XCTAssertFalse(LanguageDetector.shouldSkipTranslation("总金额 ฿164"))
    }

    func testChineseReadersStillTranslateJapaneseKana() {
        let texts = [
            "最近気になる肌悩みは？",
            "ハリのなさ",
            "乾燥",
            "总金额",
            "English label"
        ]
        let indices = LanguageDetector.indicesToTranslate(
            in: texts,
            understood: ["zh-Hans", "en"]
        )
        XCTAssertEqual(indices, [0, 1])
    }

    func testJapaneseReadersUnderstandAllJapaneseScripts() {
        let texts = ["肌", "ひらがな", "カタカナ", "สวัสดี"]
        let indices = LanguageDetector.indicesToTranslate(
            in: texts,
            understood: ["ja", "en"]
        )
        XCTAssertEqual(indices, [3])
    }

    /// On the phone "480円" was blanked out for readers who don't know Japanese
    /// or Chinese.
    func testPricesAreLeftAlone() {
        let prices = ["480円", "１２０円", "3개", "€4.50"]
        XCTAssertEqual(LanguageDetector.indicesToTranslate(in: prices, understood: ["en"]), [])
        XCTAssertEqual(LanguageDetector.indicesToTranslate(in: ["コーヒー 480円"], understood: ["en"]), [0])
    }

    func testLanguageDetectorDominantScript() {
        XCTAssertEqual(LanguageDetector.dominantScript(of: "Hello world"), .latin)
        XCTAssertEqual(LanguageDetector.dominantScript(of: "你好世界"), .han)
        XCTAssertEqual(LanguageDetector.dominantScript(of: "สวัสดีครับ"), .thai)
        XCTAssertEqual(LanguageDetector.dominantScript(of: "안녕하세요"), .hangul)
        XCTAssertEqual(LanguageDetector.dominantScript(of: "Привет мир"), .cyrillic)
        // Mixed-script outputs get a special category so the LLM retry isn't
        // triggered for legitimately bilingual labels.
        XCTAssertEqual(LanguageDetector.dominantScript(of: "Visa 1234"), .latin)
        XCTAssertEqual(LanguageDetector.dominantScript(of: "总金额"), .han)
    }

    func testLanguageDetectorRecognizesSingleCJK() {
        // Single CJK character is enough to skip translation when the user
        // understands Chinese.
        XCTAssertNotNil(LanguageDetector.detect("总"))
        XCTAssertNil(LanguageDetector.detect("a"))
    }

    func testLanguageDetectorExpectedScript() {
        XCTAssertEqual(LanguageDetector.expectedScript(forLanguageCode: "zh-Hans"), .han)
        XCTAssertEqual(LanguageDetector.expectedScript(forLanguageCode: "en"), .latin)
        XCTAssertEqual(LanguageDetector.expectedScript(forLanguageCode: "th"), .thai)
        XCTAssertEqual(LanguageDetector.expectedScript(forLanguageCode: "ko"), .hangul)
        XCTAssertEqual(LanguageDetector.expectedScript(forLanguageCode: "ar"), .arabic)
    }

    /// Real Apple Translation pipeline against SampleMenu. Requires the Japanese→English
    /// model to be installed on the simulator (Settings → General → Language &
    /// Region → Translation Languages, or first-time use will prompt to download).
    func testRealApplePipelineSampleMenu() async throws {
        let bundle = Bundle(for: Self.self)
        guard let url = bundle.url(forResource: "SampleMenu", withExtension: "png"),
              let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else {
            XCTFail("Missing SampleMenu.png in test bundle")
            return
        }

        let ocrLanguages = ["ja-JP", "en-US"]
        let understood = ["en"]

        guard let cg = image.cgImage else {
            XCTFail("Couldn't get CGImage")
            return
        }
        let boxes = try await OCRService().recognizeText(in: cg, languageHints: ocrLanguages)
        XCTAssertFalse(boxes.isEmpty, "OCR found no text")

        let texts = boxes.map(\.text)
        let toTranslate = LanguageDetector.indicesToTranslate(in: texts, understood: understood)
        let subset = toTranslate.map { texts[$0] }

        var translations = texts
        if !subset.isEmpty {
            let translated: [String]
            do {
                translated = try await AppleTranslationService().translate(
                    subset,
                    targetLanguageCode: "en"
                )
            } catch {
                throw XCTSkip("Apple Translation unavailable in this simulator: \(error.localizedDescription)")
            }
            for (offset, originalIndex) in toTranslate.enumerated() where offset < translated.count {
                translations[originalIndex] = translated[offset]
            }
        }

        let renderedCG = try ScreenshotRenderer().render(
            source: cg,
            boxes: boxes,
            translations: translations
        )
        let rendered = UIImage(cgImage: renderedCG)

        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let outURL = docs.appendingPathComponent("SampleMenu-apple-rendered.png")
        try rendered.pngData()?.write(to: outURL)
        print("APPLE_RENDER_OUTPUT \(outURL.path)")

        let renderedAttachment = XCTAttachment(image: rendered)
        renderedAttachment.name = "SampleMenu-apple-rendered.png"
        renderedAttachment.lifetime = .keepAlways
        add(renderedAttachment)

        let diagnostics = zip(boxes, translations).enumerated().map { index, pair in
            let (box, translation) = pair
            let detected = LanguageDetector.detect(box.text) ?? "?"
            return "[\(index)] lang=\(detected) rect=\(box.rect) src=\"\(box.text)\" dst=\"\(translation)\""
        }.joined(separator: "\n")
        let diag = XCTAttachment(string: diagnostics)
        diag.name = "SampleMenu-apple-diagnostics.txt"
        diag.lifetime = .keepAlways
        add(diag)
    }

    // MARK: - Samples

    private struct Result {
        let source: CGImage
        let rendered: CGImage
        let boxes: [RecognizedTextBox]
        let readBack: [RecognizedTextBox]
    }

    /// The whole path from screenshot to result, with a stand-in for Apple's
    /// translation. Every key of `translations` must be sent as one piece.
    private func translateSample(
        _ name: String, from language: String, translations: [String: String]
    ) async throws -> Result {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "png"))
        let screenshot = try XCTUnwrap(UIImage(data: Data(contentsOf: url)))
        let source = try XCTUnwrap(screenshot.cgImage)
        let engine = PseudoTranslationEngine(.phrases(translations))
        let output = try await ScreenshotTranslator.translate(
            screenshot,
            settings: AppSettings(targetLanguageCode: "en", sourceLanguages: [language], understoodLanguages: []),
            engine: engine
        )
        let boxes = output.boxes, texts = boxes.map(\.text)
        for text in translations.keys {
            XCTAssertTrue(engine.requests.contains(text), "\"\(text)\" was not sent. Sent: \(engine.requests)")
        }
        let rendered = try XCTUnwrap(output.image.cgImage)
        let image = XCTAttachment(image: UIImage(cgImage: rendered))
        image.name = "\(name)-translated.png"
        image.lifetime = .keepAlways
        add(image)
        XCTAssertEqual(rendered.width, source.width)
        XCTAssertEqual(rendered.height, source.height)

        let readBack = try await OCRService().recognizeText(in: rendered, languageHints: ["en-US"])
        for (text, translation) in translations where texts.contains(text) {
            XCTAssertTrue(
                readBack.contains { $0.text.localizedCaseInsensitiveContains(translation) },
                "\"\(translation)\" can't be read back as one piece. Read: \(readBack.map(\.text))"
            )
        }
        return Result(source: source, rendered: rendered, boxes: boxes, readBack: readBack)
    }

    private func assertUnchanged(_ result: Result, _ areas: [String: CGRect]) throws {
        for (name, rect) in areas {
            XCTAssertLessThanOrEqual(
                try largestDifference(result.source, result.rendered, in: rect), 3, "Something was drawn over \(name)"
            )
        }
    }

    /// Size, weight, color and position of a translation match the original's.
    private func assertStyleKept(
        _ result: Result, of source: String, in translation: String, bold: Bool, alignedRight: Bool = false
    ) async throws {
        let before = try XCTUnwrap(result.boxes.first { $0.text == source }?.lines.first, source)
        let after = try XCTUnwrap(result.readBack.first { $0.text.contains(translation) }?.lines.first, translation)
        XCTAssertEqual(before.isBold, bold, source)
        XCTAssertEqual(after.isBold, bold, translation)
        XCTAssertEqual(after.fontSize / before.fontSize, 1, accuracy: 0.12, translation)
        XCTAssertLessThanOrEqual(after.foreground.distance(to: before.foreground), 12, translation)
        XCTAssertEqual(after.baseline, before.baseline, accuracy: before.fontSize * 0.15, translation)
        if alignedRight {
            XCTAssertEqual(after.ink.maxX, before.ink.maxX, accuracy: 6, translation)
        } else {
            XCTAssertEqual(after.ink.minX, before.ink.minX, accuracy: 9, translation)
        }
    }

    /// Black system text on white.
    private func picture(size: CGSize, lines: [(text: String, origin: CGPoint)]) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for line in lines {
                (line.text as NSString).draw(at: line.origin, withAttributes: [.font: UIFont.systemFont(ofSize: 34)])
            }
        }
        return try XCTUnwrap(image.cgImage)
    }

    private static func attachment(_ text: String, name: String) -> XCTAttachment {
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        return attachment
    }

    /// Largest difference in any color channel (0...255) between two images
    /// within `rect`, measured from the top left.
    private func largestDifference(_ first: CGImage, _ second: CGImage, in rect: CGRect) throws -> Int {
        func pixels(_ image: CGImage) throws -> [UInt8] {
            let crop = try XCTUnwrap(image.cropping(to: rect.integral))
            var bytes = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
            let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(
                    data: buffer.baseAddress,
                    width: crop.width,
                    height: crop.height,
                    bitsPerComponent: 8,
                    bytesPerRow: crop.width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return false }
                context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
                return true
            }
            XCTAssertTrue(drawn)
            return bytes
        }
        let a = try pixels(first), b = try pixels(second)
        XCTAssertEqual(a.count, b.count)
        return zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 0
    }
}
