import XCTest
@testable import OnscreenTranslator

final class LanguageDetectorTests: XCTestCase {
    func testKoreanLabelsWithNumbersAreTranslated() {
        XCTAssertFalse(LanguageDetector.shouldSkipTranslation("취소 25"))
        XCTAssertFalse(LanguageDetector.shouldSkipTranslation("잔여 7/30"))
        XCTAssertFalse(LanguageDetector.shouldSkipTranslation("예약가능 6"))
    }

    func testStatusBarNoiseStillSkipped() {
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("ล 72"))
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("A 57"))
        XCTAssertTrue(LanguageDetector.shouldSkipTranslation("2026. 1. 31."))
    }

    func testKoreanDetectedAsKorean() {
        XCTAssertEqual(LanguageDetector.detect("취소 25", allowed: ["ko", "en"]), "ko")
    }

    func testMixedTextGoesToTheLanguageOfItsScript() {
        XCTAssertEqual(LanguageDetector.detect("Costa 커피 주문", allowed: ["ko", "ja", "en"]), "ko")
        XCTAssertEqual(LanguageDetector.detect("OK ボタンを押す", allowed: ["ko", "ja", "en"]), "ja")
    }

    func testChineseIsDetectedAmongChosenLanguages() {
        XCTAssertEqual(LanguageDetector.detect("总金额已经付款", allowed: ["zh-Hans", "en"]), "zh-Hans")
        XCTAssertEqual(LanguageDetector.detect("總金額已經付款", allowed: ["zh-Hant", "en"]), "zh-Hant")
    }

    /// Spanish and English share an alphabet, so script alone can't tell them apart.
    func testLanguagesSharingAScriptAreTranslated() {
        let texts = ["Añadir al carrito de compra", "Add this item to your shopping cart"]
        XCTAssertEqual(
            LanguageDetector.indicesToTranslate(in: texts, understood: ["en"], allowedDetectionLanguages: ["es", "en"]),
            [0]
        )
        XCTAssertEqual(
            LanguageDetector.indicesToTranslate(in: texts, understood: ["en"], allowedDetectionLanguages: ["ko", "en"]),
            []
        )
    }
}
