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

    private func isBackedUp(_ folder: URL) throws -> Bool {
        // A new URL, because this one remembers what it read before.
        let folder = URL(fileURLWithPath: folder.path)
        return try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true
    }

    @MainActor
    func testHistoryStaysOutOfBackupsUnlessTurnedOn() throws {
        let store = SettingsStore()
        let before = (store.saveHistory, store.backsUpHistory)
        defer { (store.saveHistory, store.backsUpHistory) = before }
        store.saveHistory = true

        UserDefaults.standard.removeObject(forKey: Keys.backsUpHistory)
        XCTAssertFalse(SettingsStore().backsUpHistory)
        _ = TranslationHistory()
        XCTAssertFalse(try isBackedUp(ImageStorage.directory))

        store.backsUpHistory = true
        XCTAssertTrue(try isBackedUp(ImageStorage.directory))
        store.backsUpHistory = false
        XCTAssertFalse(try isBackedUp(ImageStorage.directory))
    }

    @MainActor
    func testTurningHistoryOffDeletesIt() throws {
        let store = SettingsStore()
        let before = (store.saveHistory, store.backsUpHistory)
        defer { (store.saveHistory, store.backsUpHistory) = before }
        store.saveHistory = true
        store.backsUpHistory = true
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { _ in }
        let history = TranslationHistory()
        try history.add(outputImage: picture, sourceImage: picture, targetLanguage: "English", recognizedCount: 1)
        let record = try XCTUnwrap(history.records.first)
        XCTAssertNotNil(ImageStorage.load(name: record.sourceImageName))

        history.turnOff(in: store)
        XCTAssertFalse(AppSettings.savesHistory)
        XCTAssertFalse(AppSettings.backsUpHistory)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: ImageStorage.directory.path), ["history.json"])
        XCTAssertFalse(try isBackedUp(ImageStorage.directory))
        XCTAssertTrue(TranslationHistory().records.isEmpty)
    }

    /// Settings are always backed up, so the texts must not stay in them.
    @MainActor
    func testEarlierHistoryMovesOutOfTheSettings() throws {
        let name = "history-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).json")
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: file)
        }
        let record = TranslationRecord(
            targetLanguage: "English", sourceImageName: "a", outputImageName: "b", recognizedCount: 1,
            translatedText: "Coffee shop", originalText: "カフェ"
        )
        defaults.set(try JSONEncoder().encode([record]), forKey: Keys.history)

        XCTAssertEqual(TranslationHistory(defaults: defaults, file: file).records.map(\.id), [record.id])
        XCTAssertNil(defaults.data(forKey: Keys.history))
        XCTAssertTrue(defaults.bool(forKey: Keys.saveHistory))
        XCTAssertEqual(TranslationHistory(defaults: defaults, file: file).records.first?.originalText, "カフェ")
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
