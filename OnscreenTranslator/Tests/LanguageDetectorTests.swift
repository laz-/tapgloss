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
}
