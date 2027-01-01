import ImageIO
import UIKit

@MainActor
final class TranslationHistory: ObservableObject {
    /// One instance per process, shared by the app UI and the Shortcut intent
    /// so runs triggered from Shortcuts show up in the History tab.
    static let shared = TranslationHistory()

    @Published private(set) var records: [TranslationRecord] = []

    init() {
        load()
    }

    func add(outputImage: UIImage, sourceImage: UIImage, targetLanguage: String, recognizedCount: Int, sourceApp: String? = nil, languagePair: String? = nil, translatedText: String? = nil, originalText: String? = nil) throws {
        let id = UUID()
        let sourceName = "\(id.uuidString)-source.png"
        let outputName = "\(id.uuidString)-translated.png"
        try ImageStorage.save(sourceImage, name: sourceName)
        try ImageStorage.save(outputImage, name: outputName)

        let record = TranslationRecord(
            id: id,
            targetLanguage: targetLanguage,
            sourceImageName: sourceName,
            outputImageName: outputName,
            recognizedCount: recognizedCount,
            sourceApp: sourceApp,
            languagePair: languagePair,
            translatedText: translatedText,
            originalText: originalText
        )
        records.insert(record, at: 0)
        persist()
    }

    /// Saves a finished translation. The user already has the result, so a
    /// failure here (a full disk, say) isn't worth interrupting them for.
    func save(_ output: TranslationOutput, original: UIImage, settings: AppSettings, sourceApp: String? = nil) {
        try? add(
            outputImage: output.image,
            sourceImage: original,
            targetLanguage: settings.targetLanguage,
            recognizedCount: output.boxes.count,
            sourceApp: sourceApp,
            languagePair: output.languagePair(for: settings),
            translatedText: output.translatedText,
            originalText: output.originalText
        )
    }

    /// Takes over a translation made on the share screen, with its two pictures.
    func adopt(_ record: TranslationRecord, from folder: URL) throws {
        guard !records.contains(where: { $0.id == record.id }) else { return }
        for name in [record.sourceImageName, record.outputImageName] {
            let destination = ImageStorage.url(for: name)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.copyItem(at: folder.appendingPathComponent(name), to: destination)
        }
        let index = records.firstIndex { $0.createdAt < record.createdAt } ?? records.endIndex
        records.insert(record, at: index)
        persist()
    }

    func remove(_ record: TranslationRecord) {
        ImageStorage.delete(name: record.sourceImageName)
        ImageStorage.delete(name: record.outputImageName)
        records.removeAll { $0.id == record.id }
        persist()
    }

    func clear() {
        for record in records {
            ImageStorage.delete(name: record.sourceImageName)
            ImageStorage.delete(name: record.outputImageName)
        }
        records.removeAll()
        persist()
        // Versions from 2026 also kept a debug copy of every in-app run.
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: documents.appendingPathComponent("runs", isDirectory: true))
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Keys.history),
              let decoded = try? JSONDecoder().decode([TranslationRecord].self, from: data) else {
            records = []
            return
        }
        records = decoded
    }

    private func persist() {
        let data = try? JSONEncoder().encode(records)
        UserDefaults.standard.set(data, forKey: Keys.history)
    }
}

enum ImageStorage {
    /// Total bytes used by saved history images.
    static func totalBytes() -> Int64 {
        let keys: [URLResourceKey] = [.fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys
        ) else { return 0 }
        return files.reduce(into: Int64(0)) { total, url in
            total += Int64((try? url.resourceValues(forKeys: Set(keys)).fileSize) ?? 0)
        }
    }

    static func save(_ image: UIImage, name: String) throws {
        guard let data = image.pngData() else {
            throw TranslationError.unreadableImage
        }
        try data.write(to: url(for: name), options: .atomic)
    }

    static func load(name: String) -> UIImage? {
        UIImage(contentsOfFile: url(for: name).path)
    }

    /// A small version for lists, without decoding the whole screenshot.
    static func thumbnail(name: String, maxPixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url(for: name) as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    static func delete(name: String) {
        try? FileManager.default.removeItem(at: url(for: name))
    }

    static func url(for name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    private static var directory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("TranslatedScreenshots", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder
    }
}
