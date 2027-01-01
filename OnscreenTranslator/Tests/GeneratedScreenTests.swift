import XCTest
import UIKit
@testable import OnscreenTranslator

/// Translates every screen in `ScreenCase.all` the way the Shortcut does, with a
/// stand-in for Apple's translation, and checks for short, long and
/// right-to-left translations that
/// - exactly the right texts reach the translator
/// - nothing but the old text is drawn over: no card edges, pictures or prices
/// - translations stay on the screen, in line, and don't overlap
/// - the result can be read back.
final class GeneratedScreenTests: XCTestCase {
    func testEveryScreen() async throws {
        try await forEveryScreen { try await self.check($0) }
    }

    /// On the phone a heading was read with a bullet that wasn't there, from a
    /// box that started too far left.
    func testBulletsThatAreNotThere() throws {
        let screen = Screen(background: .black)
        screen.text("El sendero del lago", x: 100, y: 100, size: 90, bold: true, color: .white)
        screen.text("• Agua fresca", x: 100, y: 300, size: 48, color: .white)
        let bitmap = try XCTUnwrap(ScreenBitmap(screen.image))

        let heading = bitmap.measure("• El sendero del lago", in: CGRect(x: 44, y: 95, width: 900, height: 115))
        XCTAssertEqual(heading.text, "El sendero del lago")
        XCTAssertEqual(heading.ink.minX, 107, accuracy: 6)
        XCTAssertEqual(heading.fontSize, 90, accuracy: 5)
        XCTAssertTrue(heading.isBold)

        let item = bitmap.measure("• Agua fresca", in: CGRect(x: 96, y: 300, width: 330, height: 58))
        XCTAssertEqual(item.text, "• Agua fresca")
    }

    /// On the phone a heading in the shadow of the Dynamic Island got a lighter
    /// rectangle behind it.
    func testShadowBehindTextCarriesOn() throws {
        func screen(withText: Bool) -> Screen {
            let screen = Screen(background: UIColor(red: 0.98, green: 0.97, blue: 0.93, alpha: 1))
            screen.shadow(CGRect(x: 250, y: 0, width: 700, height: 90))
            if withText { screen.text("Nuestro menú de hoy", x: 90, y: 100, size: 90, bold: true) }
            return screen
        }
        let source = screen(withText: true), clean = try XCTUnwrap(ScreenBitmap(screen(withText: false).image))
        let boxes = source.recognized(), ink = try XCTUnwrap(boxes.first?.lines.first?.ink)
        let rendered = try XCTUnwrap(ScreenBitmap(ScreenshotRenderer().render(
            source: source.image, boxes: boxes, translations: ["Go"]
        )))
        // Where the long original was and the short translation isn't.
        var largest = 0, shades = Set<Int>()
        for y in Int(ink.minY) - 20..<Int(ink.maxY) + 20 {
            for x in Int(ink.minX) + 200..<Int(ink.maxX) + 20 {
                largest = max(largest, rendered.pixel(x, y).distance(to: clean.pixel(x, y)))
                shades.insert(clean.pixel(x, y).r)
            }
        }
        XCTAssertGreaterThan(shades.count, 8, "The shadow doesn't reach the text")
        XCTAssertLessThanOrEqual(largest, 5)
    }

    func testTextOnAPictureKeepsItsColor() async throws {
        let box = try await OCRService().recognizeText(in: ScreenCase.picture.image, languageHints: ["es-ES"]).first
        let line = try XCTUnwrap(box?.lines.first)
        XCTAssertGreaterThan(line.foreground.luminance, 0.9)
        XCTAssertLessThan(line.background.luminance, 0.5)
    }

    /// A translated line can be longer than the old line in its place. It still
    /// needs the background behind all of it.
    func testSubtitlesStayOnTheirBackground() throws {
        for (lines, translation) in [
            (["No sabía que el tren", "salía tan temprano."], "I didn't know the train left so early."),
            (["Creía que el último tren salía", "ayer."], "I thought the last train was leaving yesterday.")
        ] {
            let screen = Screen(background: .black)
            screen.noise(CGRect(x: 0, y: 300, width: 1206, height: 680))
            for (row, line) in lines.enumerated() {
                screen.text(line, center: 603, y: 800 + CGFloat(row) * 74, size: 57, bold: true, color: .white)
            }
            let boxes = screen.recognized()
            XCTAssertEqual(boxes.count, 1, "\(lines) were not read as one text")
            try checkRules(screen.image, boxes: boxes, translations: boxes.map { _ in translation }, name: translation)
        }
    }

    /// Random cards of headings, paragraphs and prices in any colors.
    func testRandomScreens() async throws {
        var random = SeededRandom(seed: 2027)
        let words = ["agua", "camino", "montaña", "fresco", "mercado", "ventana", "sol", "invierno", "pan", "ciudad"]
        for round in 0..<40 {
            let dark = Bool.random(using: &random)
            let paper = dark ? 0...0.2 as ClosedRange<CGFloat> : 0.85...1
            let inkRange = dark ? 0.75...1 as ClosedRange<CGFloat> : 0...0.35
            let screen = Screen(background: Self.shade(paper, &random))
            var y: CGFloat = 60
            while y < 1100 {
                let card = CGRect(x: 48, y: y, width: .random(in: 500...1110, using: &random), height: 300)
                screen.card(card, Self.shade(paper, &random))
                let size = CGFloat(Int.random(in: 30...44, using: &random)), color = Self.shade(inkRange, &random)
                var text = ""
                while true {
                    let next = (text.isEmpty ? "" : text + " ") + words.randomElement(using: &random)!
                    if Screen.width(next, size: size, bold: false) > card.width - 260 { break }
                    text = next
                }
                screen.text("El " + words.randomElement(using: &random)!, x: card.minX + 40, y: y + 30, size: size * 1.4, bold: true, color: color)
                screen.text(text, x: card.minX + 40, y: y + 130, size: size, color: color)
                screen.text("y " + words.randomElement(using: &random)!, x: card.minX + 40, y: y + 130 + size * 1.4, size: size, color: color)
                screen.text("\(Int.random(in: 10...99, using: &random)) €", right: card.maxX - 30, y: y + 40, size: size, color: color)
                y += 300 + .random(in: 4...60, using: &random)
            }
            let boxes = screen.recognized()
            for words in [1, 4, 40] {
                let translations = boxes.enumerated().map { index, box in
                    LanguageDetector.shouldSkipTranslation(box.text)
                        ? box.text : PseudoTranslationEngine.words(words, startingAt: index)
                }
                try checkRules(screen.image, boxes: boxes, translations: translations, name: "random \(round), \(words) words")
            }
        }
    }

    private static func shade(_ range: ClosedRange<CGFloat>, _ random: inout SeededRandom) -> UIColor {
        UIColor(red: .random(in: range, using: &random), green: .random(in: range, using: &random),
                blue: .random(in: range, using: &random), alpha: 1)
    }

    // MARK: - Checks

    private func check(_ screen: ScreenCase) async throws {
        let settings = AppSettings(targetLanguageCode: "en", sourceLanguages: [screen.language], understoodLanguages: [])
        let engine = PseudoTranslationEngine(.words(2))
        let output = try await ScreenshotTranslator.translate(
            UIImage(cgImage: screen.image), settings: settings, engine: engine
        )
        let sent = engine.requests
        XCTAssertEqual(sent.count, screen.sends.count, "\(screen.name) sent \(sent)")
        for text in screen.sends where !screen.misread.contains(text) {
            XCTAssertTrue(sent.contains(text), "\(screen.name): \"\(text)\" was not sent as one piece. Sent: \(sent)")
        }
        XCTAssertNil(output.partialFailureNote, screen.name)
        let attachment = XCTAttachment(image: output.image)
        attachment.name = "screen-\(screen.name).png"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Nothing overlaps or is cut off if it can all be read back.
        if screen.isReadable {
            let rendered = try XCTUnwrap(output.image.cgImage)
            let read = try await OCRService().recognizeText(in: rendered, languageHints: ["en-US"]).map(\.text)
            for (box, translation) in zip(output.boxes, output.translations) where box.text != translation {
                XCTAssertTrue(
                    read.contains { $0.contains(translation) }, "\(screen.name): \(translation) is not in \(read)"
                )
            }
        }

        try checkRules(screen.image, boxes: output.boxes, translations: output.translations, name: screen.name, screen)
        for style in [PseudoTranslationEngine.Style.words(1), .words(5), .words(40), .rightToLeft] {
            let result = try await BoxTranslator.translate(
                boxes: output.boxes, settings: settings, engine: PseudoTranslationEngine(style)
            )
            try checkRules(
                screen.image, boxes: output.boxes, translations: result.translations,
                name: "\(screen.name), \(style)", screen
            )
        }
    }

    /// What must hold for every screen and every translation.
    func checkRules(
        _ image: CGImage, boxes: [RecognizedTextBox], translations: [String], name: String, _ screen: ScreenCase? = nil
    ) throws {
        let bitmap = try XCTUnwrap(ScreenBitmap(image))
        let pieces = ScreenshotRenderer.pieces(boxes, translations, bitmap: bitmap)
        var layout = TextLayout(bitmap: bitmap, pieces: pieces)
        var onPictures: [(area: CGRect, style: TextLine)] = []
        for (index, piece) in pieces.enumerated() {
            guard let text = piece.translation else { continue }
            _ = layout.place(text, at: index, color: UIColor.black.cgColor)
            let placed = try XCTUnwrap(layout.placed.last), source = boxes[index].text
            if !piece.style.isFlat {
                let old = piece.lines.map(\.rect).reduce(CGRect.null) { $0.union($1) }
                onPictures.append((placed.intersection(old), piece.style))
            }
            if screen?.centered.contains(source) == true {
                XCTAssertEqual(placed.midX, piece.ink.midX, accuracy: 8, "\(name): \(source) lost its centering")
            }
            if screen?.atRightEdge.contains(source) == true {
                XCTAssertEqual(placed.maxX, piece.ink.maxX, accuracy: 8, "\(name): \(source) left the right edge")
            }
        }
        let page = CGRect(x: -2, y: -2, width: image.width + 4, height: image.height + 4)
        for (a, first) in layout.placed.enumerated() {
            XCTAssertTrue(page.contains(first), "\(name): text runs off the screen")
            for second in layout.placed[(a + 1)...] {
                let shared = first.intersection(second)
                XCTAssertTrue(shared.isNull || shared.width < 2 || shared.height < 4, "\(name): two translations overlap")
            }
        }

        let rendered = try ScreenshotRenderer().render(source: image, boxes: boxes, translations: translations)
        let after = try XCTUnwrap(ScreenBitmap(rendered))
        XCTAssertEqual(
            strayPixels(bitmap, after, pieces: pieces), 0, "\(name): something other than the old text was drawn over"
        )
        // The picture must not show through behind a translation.
        for (area, style) in onPictures {
            let area = area.integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            var showing = 0
            for y in Int(area.minY)..<Int(area.maxY) {
                for x in Int(area.minX)..<Int(area.maxX) {
                    let old = bitmap.pixel(x, y)
                    if old == after.pixel(x, y), old.distance(to: style.background) > ScreenBitmap.tolerance,
                       old.distance(to: style.foreground) > ScreenBitmap.tolerance { showing += 1 }
                }
            }
            XCTAssertLessThanOrEqual(showing, 20, "\(name): the picture shows through behind a translation")
        }
    }

    /// Pixels that changed although they were neither plain background nor part
    /// of a replaced text: card edges, pictures, dividers, prices.
    private func strayPixels(_ before: ScreenBitmap, _ after: ScreenBitmap, pieces: [Piece]) -> Int {
        let replaced = pieces.filter { $0.translation != nil }.flatMap { piece -> [CGRect] in
            let areas = piece.lines.map { $0.isFlat ? $0.ink : $0.rect.union($0.ink) }
            // On a picture the translation may use all of the old paragraph's
            // area, also next to a short line.
            let whole = areas.reduce(CGRect.null) { $0.union($1) }
            return (piece.style.isFlat ? areas : [whole]).map { $0.insetBy(dx: -9, dy: -9) }
        }
        let backgrounds = pieces.filter { $0.translation != nil }.map(\.style.background)
        var stray = 0
        for y in 0..<before.height {
            for x in 0..<before.width {
                let old = before.pixel(x, y)
                guard old != after.pixel(x, y), old.distance(to: after.pixel(x, y)) > 3 else { continue }
                if backgrounds.contains(where: { old.distance(to: $0) <= ScreenBitmap.tolerance }) { continue }
                if replaced.contains(where: { $0.contains(CGPoint(x: x, y: y)) }) { continue }
                stray += 1
            }
        }
        return stray
    }
}

extension XCTestCase {
    /// Nearly all the time goes to reading the screens, so this reads a few at once.
    func forEveryScreen(_ check: @escaping (ScreenCase) async throws -> Void) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (index, screen) in ScreenCase.all.enumerated() {
                if index >= 3 { try await group.next() }
                group.addTask { try await check(screen) }
            }
            try await group.waitForAll()
        }
    }
}
