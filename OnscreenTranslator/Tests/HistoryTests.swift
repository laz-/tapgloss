import XCTest
@testable import OnscreenTranslator

final class HistoryTests: XCTestCase {
    func testSearchLooksInTheAppNameAndBothTexts() {
        let record = TranslationRecord(
            targetLanguage: "English", sourceImageName: "a", outputImageName: "b", recognizedCount: 1,
            sourceApp: "Maps", translatedText: "Coffee shop", originalText: "カフェ"
        )
        for text in ["maps", "coffee", "カフェ"] { XCTAssertTrue(record.contains(text), text) }
        XCTAssertFalse(record.contains("train"))
    }

    /// Photos are often stored sideways with a note saying how to turn them.
    func testSidewaysPhotosAreTurnedUpright() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let wide = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
        let sideways = UIImage(cgImage: try XCTUnwrap(wide.cgImage), scale: 1, orientation: .right)
        let fixed = ImageScaler.downscale(sideways)
        XCTAssertEqual(fixed.imageOrientation, .up)
        XCTAssertEqual(fixed.cgImage?.width, 20)
        XCTAssertEqual(fixed.cgImage?.height, 40)
    }

    func testOpenedFileIsReadAndItsInboxCopyDeleted() throws {
        let inbox = FileManager.default.temporaryDirectory.appendingPathComponent("Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let file = inbox.appendingPathComponent("shared.png")
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { _ in }
        try XCTUnwrap(picture.pngData()).write(to: file)
        XCTAssertNotNil(IncomingImage(opening: file).image)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertNil(IncomingImage(opening: file).image)
    }

    /// The simulator can't translate, but a screen that's already readable
    /// never gets that far.
    func testReadableScreenSaysThereIsNothingToTranslate() async throws {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
            ("Good morning everyone" as NSString).draw(at: CGPoint(x: 20, y: 80), withAttributes: [.font: UIFont.systemFont(ofSize: 30)])
        }
        let settings = AppSettings(targetLanguageCode: "en", sourceLanguages: ["ja"], understoodLanguages: [])
        do {
            _ = try await ScreenshotTranslator.translate(picture, settings: settings)
            XCTFail("Expected an error")
        } catch TranslationError.nothingToTranslate {}
    }
}
