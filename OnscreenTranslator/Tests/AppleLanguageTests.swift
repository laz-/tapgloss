import XCTest
@testable import OnscreenTranslator

@MainActor
final class AppleLanguageTests: XCTestCase {
    /// What iOS answers, and what Apple's Translate app calls it.
    func testNamesMatchTheTranslateApp() {
        for (language, id, name) in [
            ("en", "en-US", "English (US)"), ("en-GB", "en-GB", "English (UK)"),
            ("es", "es-ES", "Spanish (Spain)"), ("pt", "pt-BR", "Portuguese (Brazil)"),
            ("fr", "fr-FR", "French"), ("ja", "ja-JP", "Japanese"), ("ar-AE", "ar-AE", "Arabic"),
            ("zh", "zh-Hans", "Chinese (Mandarin, Simplified)"), ("zh-TW", "zh-Hant", "Chinese (Mandarin, Traditional)"),
            ("fr-CA", "fr-CA", "French (Canada)")
        ] {
            let found = AppleLanguage(Locale.Language(identifier: language))
            XCTAssertEqual(found.id, id)
            XCTAssertEqual(found.name, name)
            XCTAssertEqual(found.code, SupportedLanguage.match(language)?.code)
        }
        XCTAssertEqual(AppleLanguage.name(for: "en"), "English")
        XCTAssertEqual(SupportedLanguage.match("English (UK)")?.code, "en")
    }

    func testAnOldChoiceBecomesTheDownloadedVariant() {
        func best(_ downloaded: Set<String>, _ preferred: [String] = ["en-US"]) -> String? {
            AppleLanguage.best(for: "en", among: AppleLanguage.fallback, downloaded: downloaded, preferred: preferred)?.id
        }
        XCTAssertEqual(best(["en-GB"]), "en-GB")
        XCTAssertEqual(best(["en-GB", "en-US"]), "en-US")
        XCTAssertEqual(best(["en-GB", "en-US"], ["en-GB"]), "en-GB")
        XCTAssertEqual(best([], ["en-GB"]), "en-GB")
        XCTAssertEqual(best([], ["ko-KR"]), "en-US")
    }

    func testSettingsKeepVariantsForAppleAndPlainCodesForTheRest() {
        let settings = AppSettings(
            targetLanguageCode: "en-US", sourceLanguages: ["es-ES", "es-MX", "en-GB", "zh-Hans"], understoodLanguages: []
        )
        XCTAssertEqual(settings.targetLanguageCode, "en")
        XCTAssertEqual(settings.sourceLanguages, ["es", "zh-Hans"])
        XCTAssertEqual(settings.sources, ["es-ES", "es-MX", "zh-Hans"])
        XCTAssertEqual(settings.variants(of: "es"), ["es-ES", "es-MX"])
        XCTAssertEqual(settings.variants(of: "ja"), ["ja"])
        XCTAssertEqual(settings.understoodLanguages, ["en"])
        XCTAssertEqual(settings.targetLanguage, "English (US)")
    }

    private func makeStore() -> SettingsStore {
        let store = SettingsStore.shared, sources = store.sources
        store.sources = ["ko-KR"]
        addTeardownBlock { @MainActor in
            store.sources = sources
            UserDefaults.standard.removeObject(forKey: Keys.awaitedLanguages)
        }
        return store
    }

    /// Closing Apple's sheet adds nothing, the sheet opens again next time, and
    /// a download that went on in the background is still noticed.
    func testClosingTheSheetChangesNothing() async {
        let store = makeStore()
        var sheets = 0, installed = false
        let downloads = LanguageDownloads(
            ask: { _, _ in sheets += 1; try? await Task.sleep(for: .seconds(0.7)) },
            isInstalled: { _, _ in installed }
        )
        for count in 1...2 {
            guard case .closed = await downloads.add("nl-NL", to: store) else { return XCTFail("not closed") }
            XCTAssertEqual(sheets, count)
            XCTAssertEqual(store.sources, ["ko-KR"])
            XCTAssertFalse(downloads.isAsking)
        }
        await downloads.addFinished(to: store)
        XCTAssertEqual(store.sources, ["ko-KR"])
        installed = true
        await downloads.addFinished(to: store)
        XCTAssertEqual(store.sources, ["ko-KR", "nl-NL"])
        XCTAssertTrue(downloads.awaited.isEmpty)
    }

    /// iOS answers at once, without a sheet, when a download is under way.
    func testADownloadUnderWayIsListed() async {
        let store = makeStore()
        let downloads = LanguageDownloads(ask: { _, _ in }, isInstalled: { _, _ in false })
        guard case .downloading = await downloads.add("nl-NL", to: store) else { return XCTFail("not downloading") }
        XCTAssertEqual(store.sources, ["ko-KR", "nl-NL"])
        guard case .downloading = downloads.status(of: "nl-NL") else { return XCTFail("wrong status") }
    }
}
