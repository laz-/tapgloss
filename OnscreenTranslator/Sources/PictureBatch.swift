import UIKit

/// Several pictures translated one after the other. iOS gives a share screen
/// little memory, so pictures wait on disk and only one is open at a time.
@MainActor
final class PictureBatch: ObservableObject {
    struct Result: Equatable {
        let original: URL
        let translated: URL
        let text: String
        /// Says that part of the picture couldn't be translated.
        let note: String?
    }

    enum State: Equatable {
        case waiting
        case working(ProcessingStage)
        case done(Result)
        /// The picture is in a language (this `AppleLanguage.id`) that isn't on.
        case languageOff(String)
        case failed(String)
    }

    struct Picture: Identifiable {
        let id: Int
        /// A copy of the picture, once it has been read.
        fileprivate(set) var original: URL?
        fileprivate(set) var state = State.waiting
    }

    /// Returns a file the batch may keep and delete.
    typealias Source = @Sendable () async throws -> URL

    @Published private(set) var pictures: [Picture]

    private let sources: [Source]
    private var settings: AppSettings
    private let savesHistory: Bool
    private let engine: any TranslationEngine
    private let folder: URL
    private var isRunning = false

    init(
        _ sources: [Source], settings: AppSettings, savesHistory: Bool,
        engine: any TranslationEngine = AppleTranslationEngine()
    ) {
        self.sources = sources
        self.settings = settings
        self.savesHistory = savesHistory
        self.engine = engine
        pictures = sources.indices.map { Picture(id: $0) }
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Pictures-\(UUID().uuidString)", isDirectory: true)
    }

    /// How many are finished, whether or not that worked.
    var finishedCount: Int {
        pictures.filter {
            switch $0.state {
            case .waiting, .working: false
            case .done, .languageOff, .failed: true
            }
        }.count
    }

    var results: [Result] {
        pictures.compactMap { if case .done(let result) = $0.state { result } else { nil } }
    }

    /// Goes through every waiting picture. One that fails doesn't stop the rest.
    func run() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        while !Task.isCancelled, let index = pictures.firstIndex(where: { $0.state == .waiting }) {
            await translate(index)
        }
    }

    /// Call `run()` afterwards for the pictures that waited for this.
    func turnOn(_ code: String) {
        settings = AppSettings(
            targetLanguageCode: settings.target,
            sourceLanguages: settings.sources + [code],
            understoodLanguages: settings.understoodLanguages,
            offersLanguages: settings.offersLanguages
        )
        retry(code)
    }

    /// Translates these pictures without the language, and stops offering any
    /// for the rest of the batch.
    func goWithout(_ code: String) {
        settings = AppSettings(
            targetLanguageCode: settings.target,
            sourceLanguages: settings.sources,
            understoodLanguages: settings.understoodLanguages,
            offersLanguages: false
        )
        retry(code)
    }

    private func retry(_ code: String) {
        for index in pictures.indices where pictures[index].state == .languageOff(code) {
            pictures[index].state = .waiting
        }
    }

    func deleteFiles() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func translate(_ index: Int) async {
        pictures[index].state = .working(.recognizing)
        do {
            let original = try await original(index)
            guard let image = ImageScaler.open(original) else { throw TranslationError.unreadableImage }
            let settings = settings
            let output = try await ScreenshotTranslator.translate(image, settings: settings, engine: engine) {
                self.pictures[index].state = .working($0)
            }
            let translated = folder.appendingPathComponent("\(index)-translated.png")
            try write(output.image, to: translated)
            if savesHistory {
                // The translation is on screen, so a full disk isn't worth an error.
                try? ShareBox.leave(output, original: original, translated: translated, settings: settings)
            }
            pictures[index].state = .done(Result(
                original: original,
                translated: translated,
                text: output.translatedText,
                note: output.partialFailureNote
            ))
        } catch TranslationError.languageOff(let code) {
            let id = await AppleLanguage.bestSource(for: code, target: settings.target)
            pictures[index].state = .languageOff(id)
        } catch TranslationError.unreadableImage {
            pictures[index].state = .failed(String(localized: "This picture couldn't be opened."))
        } catch TranslationError.noTextFound {
            pictures[index].state = .failed(String(localized: "No text found in this picture."))
        } catch {
            pictures[index].state = .failed(error.localizedDescription)
        }
    }

    /// Saved again as an upright PNG of the size that gets translated, so that
    /// it lines up with the translation.
    private func original(_ index: Int) async throws -> URL {
        if let original = pictures[index].original { return original }
        let received = try await sources[index]()
        defer { try? FileManager.default.removeItem(at: received) }
        guard let image = ImageScaler.open(received) else { throw TranslationError.unreadableImage }
        let file = folder.appendingPathComponent("\(index)-original.png")
        try write(image, to: file)
        pictures[index].original = file
        return file
    }

    private func write(_ image: UIImage, to file: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try autoreleasepool {
            guard let data = image.pngData() else { throw TranslationError.unreadableImage }
            try data.write(to: file)
        }
    }
}
