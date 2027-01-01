import XCTest
@testable import OnscreenTranslator

final class SettingsTests: XCTestCase {
    func testMatchesCodesAndNames() {
        XCTAssertEqual(SupportedLanguage.match("ko-KR")?.code, "ko")
        XCTAssertEqual(SupportedLanguage.match(" korean ")?.code, "ko")
        XCTAssertEqual(SupportedLanguage.match("en-GB")?.code, "en")
        XCTAssertEqual(SupportedLanguage.match("zh-TW")?.code, "zh-Hant")
        XCTAssertEqual(SupportedLanguage.match("zh-Hans-CN")?.code, "zh-Hans")
        XCTAssertEqual(SupportedLanguage.match("Chinese")?.code, "zh-Hans")
        XCTAssertNil(SupportedLanguage.match("Klingon"))
        XCTAssertNil(SupportedLanguage.match(""))
    }

    /// Settings saved by the previous version listed the target as an OCR language too.
    func testReadsSettingsFromThePreviousVersion() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: #function))
        defaults.removePersistentDomain(forName: #function)
        defaults.set("en", forKey: Keys.targetLanguageCode)
        defaults.set("ko-KR,en-US", forKey: Keys.ocrLanguages)
        let settings = AppSettings.fromDefaults(defaults)
        XCTAssertEqual(settings.sourceLanguages, ["ko"])
        XCTAssertEqual(settings.understoodLanguages, ["en"])
        XCTAssertEqual(settings.ocrLanguages, ["ko-KR", "en-US"])
    }

    func testAppBundlesItsLicenseAndPrivacyManifest() throws {
        let license = try XCTUnwrap(AppInfo.license)
        XCTAssertTrue(license.contains("Yesheng Liu"))
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let manifest = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        XCTAssertEqual((manifest as? [String: Any])?["NSPrivacyTracking"] as? Bool, false)
    }

    func testEveryTargetLanguageHasQuickLookTitles() {
        XCTAssertEqual(Set(ResultTitles.all.keys), Set(SupportedLanguage.all.map(\.code)))
        XCTAssertEqual(ResultTitles.forLanguage("es-ES").translated, "Traducido")
        XCTAssertEqual(ResultTitles.forLanguage("xx").translated, "Translated")
    }

    /// People whose Shortcut already works shouldn't be asked to set it up again.
    func testRecognizesAShortcutThatRanBefore() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: #function))
        defaults.removePersistentDomain(forName: #function)
        func record(from app: String?) -> TranslationRecord {
            TranslationRecord(targetLanguage: "English", sourceImageName: "a", outputImageName: "b", recognizedCount: 1, sourceApp: app)
        }
        ShortcutSetup.recordEarlierRun(from: [record(from: nil)], in: defaults)
        XCTAssertFalse(defaults.bool(forKey: Keys.shortcutHasRun))
        ShortcutSetup.recordEarlierRun(from: [record(from: nil), record(from: "Safari")], in: defaults)
        XCTAssertTrue(defaults.bool(forKey: Keys.shortcutHasRun))
    }

    func testTestBuildsAddTheirNumberToQuickLookTitles() {
        let spanish = ResultTitles.forLanguage("es")
        XCTAssertEqual(
            spanish.adding(build: "142"), ResultTitles(translated: "Traducido · 142", original: "Original · 142")
        )
        XCTAssertEqual(spanish.adding(build: nil), spanish)
        // Tests are compiled like the App Store version in this.
        XCTAssertNil(ResultTitles.shownBuild)
    }

    func testNoChosenLanguagesMeansNoLimits() {
        let settings = AppSettings(targetLanguageCode: "en", sourceLanguages: [], understoodLanguages: [])
        XCTAssertEqual(settings.ocrLanguages, [])
        XCTAssertEqual(BoxTranslator.relevantLanguageCodes(for: settings), [])
    }
}
