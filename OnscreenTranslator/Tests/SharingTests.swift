import XCTest
@testable import OnscreenTranslator

@MainActor
final class SharingTests: XCTestCase {
    private let korean = AppSettings(targetLanguageCode: "en", sourceLanguages: ["ko"], understoodLanguages: [])

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func source(_ text: String?) -> PictureBatch.Source {
        let data: Data
        if let text {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let size = CGSize(width: 900, height: 300)
            data = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                (text as NSString).draw(at: CGPoint(x: 40, y: 110), withAttributes: [.font: UIFont.systemFont(ofSize: 44)])
            }
        } else {
            data = Data("not a picture".utf8)
        }
        return {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try data.write(to: file)
            return file
        }
    }

    private let greeting = "오늘 저녁에 같이 밥 먹을래요?"
    private let spanish = "Mañana abrimos la nueva tienda del barrio"

    func testABadPictureDoesNotStopTheOthers() async throws {
        let batch = PictureBatch(
            [source(greeting), source(nil), source(greeting)],
            settings: korean, savesHistory: false, engine: PseudoTranslationEngine(.words(3))
        )
        await batch.run()
        XCTAssertEqual(batch.finishedCount, 3)
        XCTAssertEqual(batch.results.count, 2)
        XCTAssertEqual(batch.pictures[1].state, .failed("This picture couldn't be opened."))
        for result in batch.results {
            let original = try XCTUnwrap(ImageScaler.open(result.original))
            let translated = try XCTUnwrap(ImageScaler.open(result.translated))
            XCTAssertEqual(original.size, translated.size)
            XCTAssertNotEqual(original.pngData(), translated.pngData())
        }
        let file = try XCTUnwrap(batch.results.first?.translated)
        batch.deleteFiles()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testTurningOnALanguageRetriesOnlyThePicturesThatNeedIt() async throws {
        let engine = PseudoTranslationEngine(.words(3))
        let batch = PictureBatch(
            [source(greeting), source(spanish), source(spanish)], settings: korean, savesHistory: false, engine: engine
        )
        await batch.run()
        XCTAssertEqual(batch.results.count, 1)
        guard case .languageOff(let id) = batch.pictures[1].state else { return XCTFail("nothing was offered") }
        XCTAssertEqual(AppleLanguage.code(for: id), "es")
        let asked = engine.requests.count
        batch.turnOn(id)
        await batch.run()
        XCTAssertEqual(batch.results.count, 3)
        XCTAssertEqual(engine.requests.count, asked + 2)
    }

    /// iloader adds the team to the app's ID and to the ID of its parts.
    func testAppAndShareScreenAgreeOnTheirGroup() {
        for id in ["org.lazur.tapgloss", "com.example.onscreentranslator.ABCDE12345"] {
            XCTAssertEqual(ShareBox.groupID(forBundleID: id), "group.\(id)")
            XCTAssertEqual(ShareBox.groupID(forBundleID: "\(id).share"), "group.\(id)")
        }
    }

    func testSharedTranslationsMoveIntoHistoryOnce() throws {
        let box = try folder(), pictures = try folder()
        let original = pictures.appendingPathComponent("a.png"), translated = pictures.appendingPathComponent("b.png")
        for (file, color) in [(original, UIColor.red), (translated, .blue)] {
            try UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).pngData {
                color.setFill()
                $0.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
            }.write(to: file)
        }
        let output = TranslationOutput(
            image: UIImage(),
            boxes: [RecognizedTextBox(text: greeting, confidence: 1, rect: .zero)],
            translations: ["Dinner tonight?"], partialFailureNote: nil
        )
        try ShareBox.leave(output, original: original, translated: translated, settings: korean, in: box)

        let savedHistory = SettingsStore.shared.saveHistory
        addTeardownBlock { @MainActor in SettingsStore.shared.saveHistory = savedHistory }
        SettingsStore.shared.saveHistory = true
        let history = TranslationHistory()
        let before = history.records
        ShareBox.collect(into: history, settings: .shared, from: box, defaults: nil)
        ShareBox.collect(into: history, settings: .shared, from: box, defaults: nil)
        XCTAssertEqual(history.records.count, before.count + 1)
        let record = try XCTUnwrap(history.records.first)
        addTeardownBlock { @MainActor in history.remove(record) }
        XCTAssertEqual(record.translatedText, "Dinner tonight?")
        XCTAssertNotNil(ImageStorage.load(name: record.sourceImageName))
        XCTAssertNotNil(ImageStorage.load(name: record.outputImageName))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: box.path), [])

        // Left by a share screen that was open while History was turned off.
        try ShareBox.leave(output, original: original, translated: translated, settings: korean, in: box)
        SettingsStore.shared.saveHistory = false
        ShareBox.collect(into: history, settings: .shared, from: box, defaults: nil)
        XCTAssertEqual(history.records.count, before.count + 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: box.path))
    }

    func testShareScreenUsesTheAppsSettings() throws {
        let own = try XCTUnwrap(UserDefaults(suiteName: "own")), shared = try XCTUnwrap(UserDefaults(suiteName: "shared"))
        own.removePersistentDomain(forName: "own")
        shared.removePersistentDomain(forName: "shared")
        own.set("de", forKey: Keys.targetLanguageCode)
        own.set("ko-KR", forKey: Keys.ocrLanguages)
        ShareBox.publishSettings(from: own, to: shared, savesHistory: true)
        ShareBox.rememberTurningOn("es", defaults: shared)
        let settings = AppSettings.fromDefaults(shared)
        XCTAssertEqual(settings.targetLanguageCode, "de")
        XCTAssertEqual(settings.sourceLanguages, ["ko", "es"])
        XCTAssertTrue(shared.bool(forKey: Keys.saveHistory))

        let store = SettingsStore.shared
        let before = store.sources
        defer { store.sources = before }
        store.sources = ["ko"]
        ShareBox.collect(into: TranslationHistory(), settings: store, from: nil, defaults: shared)
        XCTAssertEqual(store.sources, ["ko", "es"])
    }
}
