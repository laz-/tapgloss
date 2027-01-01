import UIKit
import XCTest
@testable import OnscreenTranslator

/// Not a check: gives `ScreenshotTests` something to show in History. Apple's
/// translation doesn't run in the simulator, so these are the made-up sample
/// screens with its saved translations.
final class ScreenshotHistoryTests: XCTestCase {
    @MainActor
    func testFillHistory() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SCREENSHOTS"] == nil, "Only for screenshots")
        TranslationHistory.shared.clear()
        for (screen, app) in [(ScreenCase.trail, "Safari"), (.menu, "Photos")] {
            let original = UIImage(cgImage: screen.image)
            let settings = AppSettings(
                targetLanguageCode: "en", sourceLanguages: [screen.language], understoodLanguages: []
            )
            let output = try await ScreenshotTranslator.translate(
                original, settings: settings, engine: SavedTranslationEngine(for: screen)
            )
            TranslationHistory.shared.save(output, original: original, settings: settings, sourceApp: app)
        }
        XCTAssertEqual(TranslationHistory.shared.records.count, 2)
    }
}
