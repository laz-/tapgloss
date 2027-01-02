import XCTest
@testable import OnscreenTranslator

/// The languages of TapGloss's own menus. `scripts/check-translations` checks
/// that no text is missing.
final class MenuLanguageTests: XCTestCase {
    func testLanguageNamesFollowTheMenus() {
        let cases: [(locale: String, id: String, inList: String, inSentence: String)] = [
            ("ko", "en-US", "영어(미국)", "영어(미국)"),
            ("ja", "en-GB", "英語（イギリス）", "英語（イギリス）"),
            ("zh-Hans", "zh-Hant", "中文（普通话，繁体）", "中文（普通话，繁体）"),
            ("es", "en-US", "Inglés (EE. UU.)", "inglés (EE. UU.)"),
            ("fr", "ko-KR", "Coréen", "coréen"),
            ("vi", "ja-JP", "Tiếng Nhật", "tiếng Nhật"),
            ("en", "pt-BR", "Portuguese (Brazil)", "Portuguese (Brazil)")
        ]
        for test in cases {
            let locale = Locale(identifier: test.locale)
            XCTAssertEqual(AppleLanguage.name(for: test.id, in: locale), test.inList)
            XCTAssertEqual(AppleLanguage.nameInSentence(for: test.id, in: locale), test.inSentence)
        }
    }

    /// The share screen is a bundle of its own, with its own copy.
    func testAppAndShareScreenHaveTheSameLanguages() throws {
        let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let shareScreen = try XCTUnwrap(Bundle(url: plugIns.appendingPathComponent("ShareExtension.appex")))
        XCTAssertGreaterThan(Bundle.main.localizations.count, 9)
        XCTAssertEqual(Set(shareScreen.localizations), Set(Bundle.main.localizations))
    }
}
