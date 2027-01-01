import XCTest
@testable import OnscreenTranslator

/// What goes to the translator and what stays as it is. The cases come from
/// bugs reported in other screen translators, recreated with made-up text.
final class TextRulesTests: XCTestCase {
    func testThingsThatAreNotLanguageStay() {
        for text in [
            "www.tienda.example/ofertas", "mercado.example.com", "tienda.es/ayuda", "https://tienda.example/ofertas?id=2",
            "hola@tienda.example", "@ana_lopez", "ana_lopez92", "#verano #playa",
            "ES-2048-XK", "RX-78", "1Z999AA10123456784",
            "19,99 €", "US$ 45.00", "45 %", "10:45", "18:30 - 20:15", "5 km", "100 GB", "250 kcal", "16:9", "+34 600 000 000",
            "2027-01-01", "v2.10.3"
        ] {
            XCTAssertEqual(sent([text], from: "es"), [], "should stay as it is")
        }
    }

    /// One link or handle used to keep the whole sentence from being translated.
    func testSentencesAroundLinksAndHandlesAreTranslated() {
        for text in [
            "Escríbenos a hola@tienda.example para cambiar tu pedido.",
            "@ana_lopez ¿vienes mañana a la fiesta?",
            "https://tienda.example aquí están todas las ofertas",
            "#verano ya están aquí las rebajas de agosto"
        ] {
            XCTAssertEqual(sent([text], from: "es"), [text])
        }
        XCTAssertEqual(sent(["문의는 help@shop.example 로 보내 주세요"], from: "ko").count, 1)
    }

    /// Short units stay, but words after a number need translating.
    func testWordsAfterANumberAreTranslated() {
        for (text, language) in [
            ("3 días", "es"), ("2 años", "es"), ("12 meses", "es"), ("5 Tage", "de"), ("10 дней", "ru"), ("3 jours", "fr")
        ] {
            XCTAssertEqual(sent([text], from: language), [text])
        }
    }

    /// Whole buttons, tabs and weekdays can be a single letter.
    func testOneLetterWordsAreTranslated() {
        for (text, language) in [("是", "zh-Hans"), ("否", "zh-Hans"), ("买", "zh-Hans"), ("네", "ko"), ("홈", "ko"), ("월", "ko")] {
            XCTAssertEqual(sent([text], from: language), [text])
        }
        // A menu icon and a search field's edge have been read as these.
        for text in ["三", "口", "一"] { XCTAssertEqual(sent([text], from: "zh-Hans"), []) }
        XCTAssertEqual(sent(["480円"], from: "ja"), [])
    }

    private func sent(_ texts: [String], from language: String) -> [String] {
        LanguageDetector.indicesToTranslate(
            in: texts, understood: ["en"], allowedDetectionLanguages: [language, "en"]
        ).map { texts[$0] }
    }

    // MARK: - Joining lines

    /// The number used to be cut off, and the sentence was translated without it.
    func testNumberThatEndsASentence() {
        for (first, last) in [
            ("El puente viejo de la ciudad se terminó en", "1897."),
            ("Con la tarjeta de socio la entrada cuesta", "19,99 €."),
            ("Hoy la biblioteca cierra sus puertas a las", "18:30.")
        ] {
            XCTAssertEqual(merge([(first, 640), (last, 110)]), [first + " " + last])
        }
        XCTAssertEqual(merge([("Entrada para una persona adulta con visita", 640), ("19,99 €", 110)]).count, 2)
    }

    func testHyphenatedWordsAreRepaired() {
        XCTAssertEqual(merge([("Die neue Straßenbahn fährt ab Montag zum Haupt-", 640), ("bahnhof und zurück.", 300)]),
                       ["Die neue Straßenbahn fährt ab Montag zum Hauptbahnhof und zurück."])
        XCTAssertEqual(merge([("El ayuntamiento presentó el plan de desa-", 640), ("rrollo del barrio.", 300)]),
                       ["El ayuntamiento presentó el plan de desarrollo del barrio."])
    }

    func testRealHyphensStay() {
        XCTAssertEqual(merge([("Le musée du port ouvrira ses portes peut-", 640), ("être en avril.", 240)]),
                       ["Le musée du port ouvrira ses portes peut-être en avril."])
        XCTAssertEqual(merge([("Informationen über alle Züge der Strecke Nord-", 640), ("Süd finden Sie hier.", 300)]),
                       ["Informationen über alle Züge der Strecke Nord-Süd finden Sie hier."])
        XCTAssertEqual(merge([("Der Bus hält auf dem Weg an allen Haupt-", 640), ("und Nebenstraßen.", 300)]),
                       ["Der Bus hält auf dem Weg an allen Haupt- und Nebenstraßen."])
    }

    /// Lines of Arabic and Hebrew start at the right.
    func testRightToLeftParagraph() {
        XCTAssertEqual(merge([
            line("تصل الحافلة إلى الساحة القديمة كل نصف ساعة", right: 700, width: 640, baseline: 100),
            line("حتى منتصف الليل.", right: 700, width: 220, baseline: 146)
        ]), ["تصل الحافلة إلى الساحة القديمة كل نصف ساعة حتى منتصف الليل."])
    }

    /// German nouns and names are capitalized, also at the start of a line in a
    /// narrow chat bubble.
    func testCapitalAtTheStartOfAWrappedLine() {
        XCTAssertEqual(merge([("Kommst du mit in den", 320), ("Zoo am Samstag?", 250)]), ["Kommst du mit in den Zoo am Samstag?"])
        XCTAssertEqual(merge([("Nos vemos en", 200), ("Madrid mañana", 220)]), ["Nos vemos en Madrid mañana"])
        XCTAssertEqual(merge([("Té verde", 130), ("Té negro", 130)]).count, 2)
    }

    /// A negation must never lose its verb.
    func testCapitalsInsideASentence() {
        XCTAssertEqual(merge([("Este medicamento NO SE DEBE", 440), ("tomar con alcohol.", 290)]),
                       ["Este medicamento NO SE DEBE tomar con alcohol."])
    }

    /// Readings above kanji would be translated as a text of their own.
    func testFuriganaIsLeftOut() {
        XCTAssertEqual(merge([
            line("としょかん", left: 40, width: 80, baseline: 66, size: 15),
            line("図書館は九時に開きます", left: 40, width: 352, baseline: 100)
        ]), ["図書館は九時に開きます"])
        // A small label in kana above a headline isn't one.
        XCTAssertEqual(merge([
            line("おすすめ", left: 40, width: 72, baseline: 40, size: 18),
            line("図書館の新しい本", left: 40, width: 256, baseline: 100)
        ]).count, 2)
    }

    private func merge(_ texts: [(String, CGFloat)]) -> [String] {
        merge(texts.enumerated().map { line($1.0, left: 40, width: $1.1, baseline: 100 + CGFloat($0) * 46) })
    }

    private func merge(_ lines: [TextLine]) -> [String] {
        ParagraphMerger.merge(lines, confidences: lines.map { _ in 1 }).map(\.text)
    }

    private func line(
        _ text: String, left: CGFloat? = nil, right: CGFloat = 0, width: CGFloat, baseline: CGFloat, size: CGFloat = 32
    ) -> TextLine {
        let ink = CGRect(x: left ?? right - width, y: baseline - size * 0.75, width: width, height: size)
        return TextLine(
            text: text, rect: ink, ink: ink, baseline: baseline, fontSize: size, rows: 1, isBold: false,
            foreground: RGB(r: 0, g: 0, b: 0), background: RGB(r: 255, g: 255, b: 255), isFlat: true
        )
    }
}
