import Foundation

@MainActor
final class SettingsStore: ObservableObject {
    /// Shared with the Shortcut, which can turn a language on while the app is open.
    static let shared = SettingsStore()

    /// An `AppleLanguage.id`, like those in `sources`.
    @Published var target: String {
        didSet { UserDefaults.standard.set(target, forKey: Keys.targetLanguageCode) }
    }

    /// The languages the user wants translated, in the order they were added.
    @Published var sources: [String] {
        didSet { UserDefaults.standard.set(sources.joined(separator: ","), forKey: Keys.sourceLanguages) }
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

    /// Whether to offer the language of a screen when it's off.
    @Published var offersLanguages: Bool {
        didSet { UserDefaults.standard.set(offersLanguages, forKey: Keys.offersLanguages) }
    }

    /// Whether the Translate tab asks for Shortcut setup until the Shortcut has run.
    @Published var remindsAboutShortcut: Bool {
        didSet { UserDefaults.standard.set(remindsAboutShortcut, forKey: Keys.remindsAboutShortcut) }
    }

    func turnOn(_ id: String) {
        if !sources.contains(id) { sources.append(id) }
    }

    /// Settings from before variants had plain codes, such as "en". They turn
    /// into the variant that's already downloaded.
    func chooseVariants(among languages: [AppleLanguage]) async {
        let known = Set(languages.map(\.id))
        let old = sources.filter { !known.contains($0) }
        guard !known.contains(target) || !old.isEmpty else { return }
        let targetCode = AppleLanguage.code(for: target)
        let targets = known.contains(target) ? [target] : languages.filter { $0.code == targetCode }.map(\.id)
        let codes = Set(sources.map(AppleLanguage.code))
        var readyTargets = Set<String>(), readySources = Set<String>()
        // iOS can call an installed language missing while its service starts.
        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(0.7)) }
            for source in languages where codes.contains(source.code) && source.code != targetCode {
                for target in targets {
                    guard await AppleTranslationService.isInstalled(source: source.id, target: target) else { continue }
                    readyTargets.insert(target)
                    readySources.insert(source.id)
                }
            }
            if !readyTargets.isEmpty { break }
        }
        if !known.contains(target),
           let best = AppleLanguage.best(for: targetCode, among: languages, downloaded: readyTargets) {
            target = best.id
        }
        var chosen: [String] = []
        for source in sources {
            let id = known.contains(source) ? source : AppleLanguage.best(
                for: AppleLanguage.code(for: source), among: languages, downloaded: readySources
            )?.id ?? source
            if !chosen.contains(id) { chosen.append(id) }
        }
        if chosen != sources { sources = chosen }
    }

    @Published var saveHistory: Bool {
        didSet { UserDefaults.standard.set(saveHistory, forKey: Keys.saveHistory) }
    }

    /// Off, so that History only leaves the iPhone when the user sends it.
    @Published var backsUpHistory: Bool {
        didSet {
            UserDefaults.standard.set(backsUpHistory, forKey: Keys.backsUpHistory)
            ImageStorage.applyBackupChoice()
        }
    }

    @Published var historyLimit: HistoryLimit {
        didSet { UserDefaults.standard.set(historyLimit.rawValue, forKey: Keys.historyLimit) }
    }

    @Published var includeOriginalInResult: Bool {
        didSet { UserDefaults.standard.set(includeOriginalInResult, forKey: Keys.includeOriginalInResult) }
    }

    init() {
        let settings = AppSettings.fromDefaults()
        target = settings.target
        sources = settings.sources
        understoodLanguageCodes = settings.understoodLanguages.filter { $0 != settings.targetLanguageCode }
        offersLanguages = settings.offersLanguages
        remindsAboutShortcut = UserDefaults.standard.object(forKey: Keys.remindsAboutShortcut) as? Bool ?? true
        saveHistory = AppSettings.savesHistory
        backsUpHistory = AppSettings.backsUpHistory
        historyLimit = HistoryLimit.saved()
        includeOriginalInResult = UserDefaults.standard.object(forKey: Keys.includeOriginalInResult) as? Bool ?? true
    }

    func snapshot() -> AppSettings {
        AppSettings(
            targetLanguageCode: target,
            sourceLanguages: sources,
            understoodLanguages: understoodLanguageCodes,
            offersLanguages: offersLanguages
        )
    }
}

/// How much room History may take before the oldest entries go, in MB.
enum HistoryLimit: Int, CaseIterable, Identifiable {
    case small = 100, medium = 500, large = 1000, none = 0

    var id: Int { rawValue }
    var bytes: Int64? { self == .none ? nil : Int64(rawValue) * 1_000_000 }
    var name: String {
        switch self {
        case .small: "100 MB"
        case .medium: "500 MB"
        case .large: "1 GB"
        case .none: "No Limit"
        }
    }

    static func saved(in defaults: UserDefaults = .standard) -> HistoryLimit {
        (defaults.object(forKey: Keys.historyLimit) as? Int).flatMap { HistoryLimit(rawValue: $0) } ?? .medium
    }
}

struct AppSettings: Sendable {
    /// `AppleLanguage` ids, for asking Apple and for showing. The codes below
    /// are for telling languages apart.
    let target: String
    let sources: [String]
    let targetLanguageCode: String
    /// Languages to translate from. Empty means "work it out from the screen".
    let sourceLanguages: [String]
    /// Languages to leave alone. Always includes the target language.
    let understoodLanguages: [String]
    /// Whether to offer the language of a screen when it's off.
    let offersLanguages: Bool

    var targetLanguage: String { AppleLanguage.name(for: target) }

    /// Languages Vision should look for, most important first.
    var ocrLanguages: [String] {
        guard !sourceLanguages.isEmpty else { return [] }
        var seen = Set<String>()
        return (sourceLanguages + understoodLanguages)
            .compactMap { SupportedLanguage.match($0)?.ocrCode }
            .filter { seen.insert($0).inserted }
    }

    init(
        targetLanguageCode: String, sourceLanguages: [String], understoodLanguages: [String],
        offersLanguages: Bool = true
    ) {
        self.offersLanguages = offersLanguages
        let targetCode = AppleLanguage.code(for: targetLanguageCode)
        target = targetLanguageCode
        sources = sourceLanguages.filter { AppleLanguage.code(for: $0) != targetCode }
        var seen = Set<String>()
        self.sourceLanguages = sources.map(AppleLanguage.code).filter { seen.insert($0).inserted }
        self.targetLanguageCode = targetCode
        self.understoodLanguages = [targetCode] + understoodLanguages.filter { $0 != targetCode }
    }

    /// What to ask Apple for when a text is in this language.
    func variants(of code: String) -> [String] {
        let chosen = sources.filter { AppleLanguage.code(for: $0) == code }
        return chosen.isEmpty ? [code] : chosen
    }

    func withTarget(_ code: String) -> AppSettings {
        AppSettings(
            targetLanguageCode: code, sourceLanguages: sources,
            understoodLanguages: understoodLanguages, offersLanguages: offersLanguages
        )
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
            sourceLanguages: defaults.string(forKey: Keys.sourceLanguages)?
                .split(separator: ",").map(String.init) ?? codes(Keys.ocrLanguages),
            understoodLanguages: codes(Keys.understoodLanguages),
            // "Don't Ask Again" used to be kept for each language, out of sight.
            offersLanguages: defaults.object(forKey: Keys.offersLanguages) as? Bool
                ?? codes(Keys.declinedLanguages).isEmpty
        )
    }

    /// Off until the user turns it on during setup. People who already have a
    /// History from before setup existed keep saving to it.
    static var savesHistory: Bool {
        UserDefaults.standard.object(forKey: Keys.saveHistory) as? Bool
            ?? (UserDefaults.standard.data(forKey: Keys.history) != nil)
    }

    static var backsUpHistory: Bool { UserDefaults.standard.bool(forKey: Keys.backsUpHistory) }
}

enum Keys {
    static let targetLanguageCode = "targetLanguageCode"
    static let sourceLanguages = "sourceLanguages"
    /// Only read, for languages chosen before they had variants.
    static let ocrLanguages = "ocrLanguages"
    static let understoodLanguages = "understoodLanguages"
    static let awaitedLanguages = "awaitedLanguages"
    static let offersLanguages = "offersLanguages"
    static let remindsAboutShortcut = "remindsAboutShortcut"
    /// Only read, for answers given before `offersLanguages` existed.
    static let declinedLanguages = "declinedLanguages"
    /// Only read, for a History from before it had a file of its own. Settings
    /// are always backed up, so nothing from a screen may be kept in them.
    static let history = "translationHistory"
    static let saveHistory = "saveShortcutRunsToHistory"
    static let backsUpHistory = "backsUpHistory"
    static let historyLimit = "historyLimit"
    static let includeOriginalInResult = "includeOriginalInResult"
    static let didCompleteSetup = "didCompleteSetup"
    static let setupStep = "setupStep"
    static let shortcutHasRun = "shortcutHasRun"
}
