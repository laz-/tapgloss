import Foundation

/// What the app and its share screen pass each other. iOS runs them apart, with
/// storage of their own, so they meet in a shared folder (an app group). The
/// share screen reads a copy of the settings and leaves its translations here
/// until the app is next opened.
enum ShareBox {
    private static let turnedOnKey = "turnedOnWhileSharing"

    /// The app's ID with "group." in front, in every build. iloader creates that
    /// same group when it signs the app again under a longer ID.
    static func groupID(forBundleID id: String) -> String {
        let suffix = ".share"
        return "group." + (id.hasSuffix(suffix) ? String(id.dropLast(suffix.count)) : id)
    }

    private static let group = groupID(forBundleID: Bundle.main.bundleIdentifier ?? "")

    /// Nil when the app was signed without the group. Sharing then still
    /// translates, with iOS's language and without History.
    private static let folder = FileManager.default
        .containerURL(forSecurityApplicationGroupIdentifier: group)?
        .appendingPathComponent("Shared translations", isDirectory: true) // Not translated

    static var defaults: UserDefaults? { folder == nil ? nil : UserDefaults(suiteName: group) }

    // MARK: - In the app

    static func publishSettings(
        from own: UserDefaults = .standard, to shared: UserDefaults? = defaults,
        savesHistory: Bool = AppSettings.savesHistory
    ) {
        guard let shared else { return }
        for key in [Keys.targetLanguageCode, Keys.sourceLanguages, Keys.ocrLanguages, Keys.understoodLanguages] {
            shared.set(own.string(forKey: key), forKey: key)
        }
        shared.set(AppSettings.fromDefaults(own).offersLanguages, forKey: Keys.offersLanguages)
        shared.set(savesHistory, forKey: Keys.saveHistory)
    }

    /// Moves what the share screen left into History and Settings.
    @MainActor
    static func collect(
        into history: TranslationHistory, settings: SettingsStore,
        from folder: URL? = folder, defaults: UserDefaults? = defaults
    ) {
        for code in defaults?.stringArray(forKey: turnedOnKey) ?? [] { settings.turnOn(code) }
        defaults?.removeObject(forKey: turnedOnKey)

        // The share screen may have been open while History was turned off.
        guard settings.saveHistory else { return discard(folder) }
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil
        ) else { return }
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let record = try? JSONDecoder().decode(TranslationRecord.self, from: data),
                  (try? history.adopt(record, from: folder)) != nil else { continue }
            for used in [file] + [record.sourceImageName, record.outputImageName].map(folder.appendingPathComponent) {
                try? FileManager.default.removeItem(at: used)
            }
        }
    }

    /// Deletes translations that the app hasn't moved into History yet.
    static func discard(_ folder: URL? = folder) {
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: - On the share screen

    /// Before the app has been opened once there is no copy of the settings,
    /// and the defaults stand in.
    static var settings: AppSettings { AppSettings.fromDefaults(defaults ?? .standard) }

    static var savesHistory: Bool { defaults?.bool(forKey: Keys.saveHistory) ?? false }

    /// The app turns it on for good the next time it's opened.
    static func rememberTurningOn(_ code: String, defaults: UserDefaults? = defaults) {
        guard let defaults else { return }
        let codes = defaults.stringArray(forKey: turnedOnKey) ?? []
        if !codes.contains(code) { defaults.set(codes + [code], forKey: turnedOnKey) }
        // So that sharing again before that doesn't ask again.
        let on = AppSettings.fromDefaults(defaults).sources
        if !on.contains(code) { defaults.set((on + [code]).joined(separator: ","), forKey: Keys.sourceLanguages) }
    }

    /// The record is written last, so the app never finds one without pictures.
    static func leave(
        _ output: TranslationOutput, original: URL, translated: URL, settings: AppSettings, in folder: URL? = folder
    ) throws {
        guard let folder else { return }
        let id = UUID()
        let record = TranslationRecord(
            id: id,
            targetLanguage: settings.targetLanguage,
            sourceImageName: "\(id.uuidString)-source.png",
            outputImageName: "\(id.uuidString)-translated.png",
            recognizedCount: output.boxes.count,
            languagePair: output.languagePair(for: settings),
            translatedText: output.translatedText,
            originalText: output.originalText
        )
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // They wait here for the app, which applies the user's choice.
        ImageStorage.setBackup(of: folder, allowed: false)
        try files.copyItem(at: original, to: folder.appendingPathComponent(record.sourceImageName))
        try files.copyItem(at: translated, to: folder.appendingPathComponent(record.outputImageName))
        try JSONEncoder().encode(record).write(
            to: folder.appendingPathComponent("\(id.uuidString).json"), options: .atomic
        )
    }
}
