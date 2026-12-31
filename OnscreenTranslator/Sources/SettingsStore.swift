import Foundation

@MainActor
final class SettingsStore: ObservableObject {
    @Published var targetLanguageCode: String {
        didSet { UserDefaults.standard.set(targetLanguageCode, forKey: Keys.targetLanguageCode) }
    }

    /// Codes of the languages the user wants translated.
    @Published var sourceLanguageCodes: [String] {
        didSet {
            let ocrCodes = sourceLanguageCodes.compactMap { SupportedLanguage.match($0)?.ocrCode }
            UserDefaults.standard.set(ocrCodes.joined(separator: ","), forKey: Keys.ocrLanguages)
        }
    }

    /// Languages to leave alone, besides the target language.
    @Published var understoodLanguageCodes: [String] {
        didSet {
            UserDefaults.standard.set(
                understoodLanguageCodes.joined(separator: ","),
                forKey: Keys.understoodLanguages
            )
        }
    }

    @Published var saveHistory: Bool {
        didSet { UserDefaults.standard.set(saveHistory, forKey: Keys.saveHistory) }
    }

    @Published var includeOriginalInResult: Bool {
        didSet { UserDefaults.standard.set(includeOriginalInResult, forKey: Keys.includeOriginalInResult) }
    }

    init() {
        let settings = AppSettings.fromDefaults()
        targetLanguageCode = settings.targetLanguageCode
        sourceLanguageCodes = settings.sourceLanguages
        understoodLanguageCodes = settings.understoodLanguages.filter { $0 != settings.targetLanguageCode }
        saveHistory = AppSettings.savesHistory
        includeOriginalInResult = UserDefaults.standard.object(forKey: Keys.includeOriginalInResult) as? Bool ?? true
    }

    func snapshot() -> AppSettings {
        AppSettings(
            targetLanguageCode: targetLanguageCode,
            sourceLanguages: sourceLanguageCodes,
            understoodLanguages: understoodLanguageCodes
        )
    }
}

struct AppSettings: Sendable {
    let targetLanguageCode: String
    /// Languages to translate from. Empty means "work it out from the screen".
    let sourceLanguages: [String]
    /// Languages to leave alone. Always includes the target language.
    let understoodLanguages: [String]

    var targetLanguage: String { SupportedLanguage.promptName(forCode: targetLanguageCode) }

    /// Languages Vision should look for, most important first.
    var ocrLanguages: [String] {
        guard !sourceLanguages.isEmpty else { return [] }
        var seen = Set<String>()
        return (sourceLanguages + understoodLanguages)
            .compactMap { SupportedLanguage.match($0)?.ocrCode }
            .filter { seen.insert($0).inserted }
    }

    init(targetLanguageCode: String, sourceLanguages: [String], understoodLanguages: [String]) {
        self.targetLanguageCode = targetLanguageCode
        self.sourceLanguages = sourceLanguages.filter { $0 != targetLanguageCode }
        self.understoodLanguages = [targetLanguageCode] + understoodLanguages.filter { $0 != targetLanguageCode }
    }

    func withTarget(_ code: String) -> AppSettings {
        AppSettings(targetLanguageCode: code, sourceLanguages: sourceLanguages, understoodLanguages: understoodLanguages)
    }

    static func fromDefaults(_ defaults: UserDefaults = .standard) -> AppSettings {
        func codes(_ key: String) -> [String] {
            (defaults.string(forKey: key) ?? "")
                .split(separator: ",")
                .compactMap { SupportedLanguage.match(String($0))?.code }
        }
        return AppSettings(
            targetLanguageCode: defaults.string(forKey: Keys.targetLanguageCode)
                ?? SupportedLanguage.deviceDefault.code,
            sourceLanguages: codes(Keys.ocrLanguages),
            understoodLanguages: codes(Keys.understoodLanguages)
        )
    }

    /// Off until the user turns it on during setup. People who already have a
    /// History from before setup existed keep saving to it.
    static var savesHistory: Bool {
        UserDefaults.standard.object(forKey: Keys.saveHistory) as? Bool
            ?? (UserDefaults.standard.data(forKey: Keys.history) != nil)
    }
}

enum Keys {
    static let targetLanguageCode = "targetLanguageCode"
    static let ocrLanguages = "ocrLanguages"
    static let understoodLanguages = "understoodLanguages"
    static let history = "translationHistory"
    static let saveHistory = "saveShortcutRunsToHistory"
    static let includeOriginalInResult = "includeOriginalInResult"
    static let didCompleteSetup = "didCompleteSetup"
    static let setupStep = "setupStep"
}
