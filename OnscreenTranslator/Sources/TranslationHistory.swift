import ImageIO
import UIKit

@MainActor
final class TranslationHistory: ObservableObject {
    /// One instance per process, shared by the app UI and the Shortcut intent
    /// so runs triggered from Shortcuts show up in the History tab.
    static let shared = TranslationHistory()

    @Published private(set) var records: [TranslationRecord] = []

    private let defaults: UserDefaults
    private let file: URL

    init(defaults: UserDefaults = .standard, file: URL = ImageStorage.url(for: "history.json")) {
        self.defaults = defaults
        self.file = file
        ImageStorage.applyBackupChoice()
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
        prune(to: .saved(in: defaults))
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
        prune(to: .saved(in: defaults))
    }

    /// The oldest entries, which have to go for the rest to fit. Never the newest.
    func excess(over limit: HistoryLimit) -> [TranslationRecord] {
        guard let bytes = limit.bytes else { return [] }
        var total: Int64 = 0
        let fitting = records.prefix(while: { record in
            total += ImageStorage.bytes(of: record)
            return total <= bytes
        })
        return Array(records.dropFirst(max(fitting.count, 1)))
    }

    func prune(to limit: HistoryLimit) {
        let old = excess(over: limit)
        guard !old.isEmpty else { return }
        for record in old {
            ImageStorage.delete(name: record.sourceImageName)
            ImageStorage.delete(name: record.outputImageName)
        }
        records.removeLast(old.count)
        persist()
    }

    func remove(_ record: TranslationRecord) {
        ImageStorage.delete(name: record.sourceImageName)
        ImageStorage.delete(name: record.outputImageName)
        records.removeAll { $0.id == record.id }
        persist()
    }

    /// Stops saving and deletes what was saved.
    func turnOff(in settings: SettingsStore) {
        settings.saveHistory = false
        settings.backsUpHistory = false
        // So that the share screen stops too.
        ShareBox.publishSettings()
        clear()
    }

    func clear() {
        // The whole folder, in case a picture lost its entry.
        for folder in [ImageStorage.directory, ImageStorage.oldDebugFolder] {
            try? FileManager.default.removeItem(at: folder)
        }
        ShareBox.discard()
        records.removeAll()
        ImageStorage.applyBackupChoice()
        persist()
    }

    private func load() {
        if let data = FileManager.default.contents(atPath: file.path) {
            records = (try? JSONDecoder().decode([TranslationRecord].self, from: data)) ?? []
        } else if let data = defaults.data(forKey: Keys.history),
                  let decoded = try? JSONDecoder().decode([TranslationRecord].self, from: data) {
            records = decoded
            guard persist() else { return }
            // Having a History used to stand in for this choice.
            if defaults.object(forKey: Keys.saveHistory) == nil { defaults.set(true, forKey: Keys.saveHistory) }
            defaults.removeObject(forKey: Keys.history)
            // Nobody chose a limit yet, so an update mustn't delete anything.
            if !excess(over: .saved(in: defaults)).isEmpty {
                defaults.set(HistoryLimit.none.rawValue, forKey: Keys.historyLimit)
            }
        }
    }

    @discardableResult
    private func persist() -> Bool {
        do {
            try JSONEncoder().encode(records).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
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

    static func bytes(of record: TranslationRecord) -> Int64 {
        [record.sourceImageName, record.outputImageName].reduce(into: 0) { total, name in
            total += Int64((try? url(for: name).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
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

    /// Versions from 2026 also kept a debug copy of every in-app run.
    static var oldDebugFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("runs", isDirectory: true)
    }

    /// Keeps History out of iCloud and computer backups, or lets it in.
    static func applyBackupChoice() {
        setBackup(of: directory, allowed: AppSettings.savesHistory && AppSettings.backsUpHistory)
        setBackup(of: oldDebugFolder, allowed: false)
    }

    /// For a folder, this covers everything in it.
    static func setBackup(of folder: URL, allowed: Bool) {
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = !allowed
        try? folder.setResourceValues(values)
    }

    static func url(for name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    static var directory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("TranslatedScreenshots", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder
    }
}
