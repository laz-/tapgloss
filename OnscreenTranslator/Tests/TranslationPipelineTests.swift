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

    /// Everything except Apple's translation, which the simulator lacks: read
    /// the sample screenshot, draw in made-up translations, and read the result
    /// back. The reader knows Chinese, so the prices ("480円") must be left alone.
    func testMadeUpTranslationsReplaceTheSourceText() async throws {
        let source = try sampleMenu()
        let boxes = try await OCRService().recognizeText(in: source, languageHints: ["ja-JP", "en-US"])
        let texts = boxes.map(\.text)
        add(Self.attachment(texts.joined(separator: "\n---\n"), name: "SampleMenu-recognized.txt"))

        let toTranslate = Set(LanguageDetector.indicesToTranslate(in: texts, understood: ["en", "zh-Hans"]))
        let skipped = Set(texts.indices).subtracting(toTranslate)
        XCTAssertTrue(skipped.contains { texts[$0].contains("480") }, "The price should not be translated")

        // "抹茶ラテ" isn't used here because Vision misreads its first character.
        let madeUp = [
            (source: "本日のメニュー", translation: "Menu for today"),
            (source: "ブレンドコーヒー", translation: "House coffee"),
            (source: "バタートースト", translation: "Thick toast"),
            (source: "いちごのケーキ", translation: "Berry cake")
        ]
        var translations = texts.indices.map { toTranslate.contains($0) ? "Sample" : texts[$0] }
        var expected: [(text: String, rect: CGRect)] = []
        for entry in madeUp {
            let index = try XCTUnwrap(
                texts.firstIndex { $0.contains(entry.source) },
                "\(entry.source) was not read from the screenshot"
            )
            XCTAssertTrue(toTranslate.contains(index), "\(entry.source) should be translated")
            translations[index] = entry.translation
            expected.append((entry.translation, boxes[index].rect))
        }

        let rendered = try ScreenshotRenderer().render(
            source: source,
            boxes: boxes,
            translations: translations,
            skippedIndices: skipped
        )
        let image = XCTAttachment(image: UIImage(cgImage: rendered))
        image.name = "SampleMenu-made-up-translations.png"
        image.lifetime = .keepAlways
        add(image)
        XCTAssertEqual(rendered.width, source.width)
        XCTAssertEqual(rendered.height, source.height)

        let readBack = try await OCRService().recognizeText(in: rendered, languageHints: ["en-US", "ja-JP"])
        add(Self.attachment(readBack.map(\.text).joined(separator: "\n---\n"), name: "SampleMenu-read-back.txt"))
        for (text, rect) in expected {
            XCTAssertTrue(
                readBack.contains { $0.rect.intersects(rect) && $0.text.localizedCaseInsensitiveContains(text) },
                "\"\(text)\" is not readable where the original text was"
            )
        }
        for entry in madeUp {
            XCTAssertFalse(readBack.contains { $0.text.contains(entry.source) }, "\(entry.source) still shows")
        }

        for index in skipped {
            XCTAssertLessThanOrEqual(
                try largestDifference(source, rendered, in: boxes[index].rect), 3,
                "\(texts[index]) was drawn over"
            )
        }
        let coffeeIcon = CGRect(x: 70, y: 885, width: 195, height: 190)
        XCTAssertLessThanOrEqual(try largestDifference(source, rendered, in: coffeeIcon), 3, "The picture changed")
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

    func testRendererIgnoresNonFiniteGlyphRects() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: 200,
            height: 100,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(UIColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        let image = try XCTUnwrap(context.makeImage())
        let box = RecognizedTextBox(
            text: "テスト",
            confidence: 1,
            rect: CGRect(x: 20, y: 20, width: 100, height: 30),
            glyphRects: [
                CGRect(x: CGFloat.nan, y: 20, width: 10, height: 20),
                CGRect(x: 20, y: 20, width: 10, height: 20)
            ]
        )

        XCTAssertNoThrow(try ScreenshotRenderer().render(
            source: image,
            boxes: [box],
            translations: ["测试"]
        ))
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

    private func sampleMenu() throws -> CGImage {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "SampleMenu", withExtension: "png"))
        return try XCTUnwrap(UIImage(data: Data(contentsOf: url))?.cgImage)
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
