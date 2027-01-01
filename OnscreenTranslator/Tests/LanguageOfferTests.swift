import XCTest
@testable import OnscreenTranslator

final class LanguageOfferTests: XCTestCase {
    private func offer(
        _ texts: [String], on: [String] = ["ko"], into target: String = "en", offers: Bool = true
    ) -> String? {
        LanguageFinder.languageToOffer(in: texts, settings: AppSettings(
            targetLanguageCode: target, sourceLanguages: on, understoodLanguages: [], offersLanguages: offers
        ))?.code
    }

    /// Every test screen, with only some other language turned on.
    func testEveryScreenOffersItsLanguage() async throws {
        try await forEveryScreen { screen in
            // Too little text to be sure of.
            if screen.name == "picture" { return }
            let on = screen.language == "ko" ? "es" : "ko"
            let settings = AppSettings(targetLanguageCode: "en", sourceLanguages: [on], understoodLanguages: [])
            let engine = PseudoTranslationEngine(.words(2))
            do {
                _ = try await ScreenshotTranslator.translate(UIImage(cgImage: screen.image), settings: settings, engine: engine)
                XCTFail("\(screen.name): nothing was offered")
            } catch TranslationError.languageOff(let code) {
                XCTAssertEqual(code, screen.language, screen.name)
            }
            XCTAssertEqual(engine.requests, [], "\(screen.name) was translated before asking")
        }
    }

    func testNoFalseAlarms() {
        let spanish = ["Mañana abrimos la nueva tienda del barrio, os esperamos a todos."]
        XCTAssertEqual(offer(spanish), "es")
        XCTAssertNil(offer(spanish, on: ["es"]), "already on")
        XCTAssertNil(offer(spanish, into: "es"), "the user's own language")
        XCTAssertNil(offer(spanish, offers: false), "switched off")
        XCTAssertNil(offer(spanish, on: []), "no languages chosen means all of them")

        XCTAssertNil(offer(["Tomorrow we open the new shop around the corner"]))
        XCTAssertNil(offer(["Cancelar"]), "one word")
        XCTAssertNil(offer(["Samsung Galaxy", "Nike Air Max", "Spotify", "Netflix", "Uniqlo"]), "brands")
        XCTAssertNil(offer(["10:45", "75%", "https://tienda.example/ofertas-de-verano", "@ana_lopez"]))
        XCTAssertNil(offer(["커피 주문", "따뜻한 아메리카노 한 잔 주세요", "Café con leche"]), "a few foreign words")
        XCTAssertNil(offer(["I morgon öppnar vi den nya butiken runt hörnet, välkomna alla"]), "Swedish isn't offered")
        XCTAssertNil(offer(["限时优惠活动"], on: ["ja"]), "could be Japanese")
    }

    func testCheckingIsQuick() {
        let page = Array(repeating: "Mañana abrimos la nueva tienda del barrio, os esperamos a todos.", count: 60)
        _ = offer(page)
        let start = Date()
        for _ in 0..<20 { _ = offer(page) }
        let each = Date().timeIntervalSince(start) / 20
        print("Language check: \(Int(each * 1_000_000)) µs for a full page")
        XCTAssertLessThan(each, 0.2)
    }

    @MainActor
    func testAnswersAreRemembered() {
        let store = SettingsStore.shared
        let on = store.sourceLanguageCodes
        defer {
            store.sourceLanguageCodes = on
            store.offersLanguages = true
        }
        store.turnOn("th")
        store.turnOn("th")
        XCTAssertEqual(AppSettings.fromDefaults().sourceLanguages.filter { $0 == "th" }, ["th"])
        store.offersLanguages = false
        XCTAssertFalse(AppSettings.fromDefaults().offersLanguages)
        store.offersLanguages = true
        XCTAssertTrue(AppSettings.fromDefaults().offersLanguages)
    }

    /// "Don't Ask Again" was first kept for each language, with no way back.
    func testEarlierAnswersSwitchOffersOff() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: #function))
        defaults.removePersistentDomain(forName: #function)
        XCTAssertTrue(AppSettings.fromDefaults(defaults).offersLanguages, "on by default")
        defaults.set("ja", forKey: Keys.declinedLanguages)
        XCTAssertFalse(AppSettings.fromDefaults(defaults).offersLanguages)
        defaults.set(true, forKey: Keys.offersLanguages)
        XCTAssertTrue(AppSettings.fromDefaults(defaults).offersLanguages, "switched back on in Settings")
    }
}
