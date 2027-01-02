import SwiftUI

/// Whether Apple's translation languages are on this iPhone, and Apple's sheet
/// for downloading them. All iOS tells an app is whether a pair is installed.
/// It doesn't say if the sheet was closed with or without starting a download.
@MainActor
final class LanguageDownloads: ObservableObject {
    static let shared = LanguageDownloads()

    enum Status: Equatable {
        /// `asking` is while Apple's sheet is open.
        case checking, ready, missing, asking, downloading(since: Date), unsupported
    }

    enum Answer {
        case installed, downloading
        /// The sheet was closed. A download may have been started or not.
        case closed
        case failed(String)
    }

    @Published private(set) var statuses: [String: Status] = [:]
    @Published private(set) var errorMessage: String?
    /// Languages to add once they're downloaded, with when they were asked for.
    @Published private(set) var awaited: [String: Date] {
        didSet { UserDefaults.standard.set(awaited, forKey: Keys.awaitedLanguages) }
    }
    private var checkedTarget = ""
    private let ask: @MainActor (String, String) async throws -> Void
    private let isInstalled: @MainActor (String, String) async -> Bool

    init(
        ask: @escaping @MainActor (String, String) async throws -> Void = {
            try await AppleTranslationService().download(source: $0, target: $1)
        },
        isInstalled: @escaping @MainActor (String, String) async -> Bool = {
            await AppleTranslationService.isInstalled(source: $0, target: $1)
        }
    ) {
        self.ask = ask
        self.isInstalled = isInstalled
        awaited = UserDefaults.standard.dictionary(forKey: Keys.awaitedLanguages) as? [String: Date] ?? [:]
    }

    func status(of id: String) -> Status { statuses[id] ?? .checking }

    /// iOS can only show one sheet at a time.
    var isAsking: Bool { statuses.values.contains(.asking) }

    /// The languages that may be downloading, for a line on screen.
    var recentlyAwaited: [String] {
        awaited.filter { $0.value.timeIntervalSinceNow > -600 }.keys.sorted()
    }

    /// Keeps the statuses right while they're on screen. iOS can call an
    /// installed language missing while its translation service starts, so a
    /// download is only offered after several checks agree. Checking goes on
    /// after that, to notice languages that finish downloading or arrive some
    /// other way.
    func watch(_ settings: SettingsStore) async {
        let target = settings.target
        let sources = settings.snapshot().sources
        if checkedTarget != target {
            checkedTarget = target
            statuses = statuses.filter { $0.value == .asking }
        }
        var checks = 0
        while !Task.isCancelled {
            checks += 1
            for id in sources where statuses[id] != .asking {
                let result = await check(id, target: target)
                // The sheet may have been opened in the meantime.
                guard !Task.isCancelled, statuses[id] != .asking else { continue }
                if result != .ready {
                    if checks < 4 { continue }
                    // Stalled downloads get their button back.
                    if case .downloading(let since) = statuses[id], since.timeIntervalSinceNow > -600 { continue }
                }
                if statuses[id] != result { statuses[id] = result }
            }
            await addFinished(to: settings)
            if awaited.isEmpty, sources.allSatisfy({ statuses[$0] == .ready }) { return }
            try? await Task.sleep(for: .seconds(checks < 4 ? 0.7 : 3))
        }
    }

    private func check(_ id: String, target: String) async -> Status {
        if await isInstalled(id, target) { return .ready }
        return await AppleTranslationService.canTranslate(source: id, target: target) ? .missing : .unsupported
    }

    /// Opens Apple's sheet, for a language that's already listed or not.
    @discardableResult
    func download(_ id: String, target: String) async -> Answer {
        guard !isAsking else { return .closed }
        errorMessage = nil
        statuses[id] = .asking
        let asked = Date()
        var answer = Answer.closed
        do {
            try await ask(id, target)
            // Without a sheet, iOS answers at once: the language is there, or
            // on its way.
            if Date().timeIntervalSince(asked) < 0.5 { answer = .downloading }
        } catch let error where error is CancellationError || (error as? CocoaError)?.code == .userCancelled {
            // Closing Apple's sheet isn't a failure.
        } catch {
            let message = String(localized: "\(AppleLanguage.name(for: id)) didn't download. \(error.localizedDescription)")
            errorMessage = message
            answer = .failed(message)
        }
        if await isInstalled(id, target) {
            errorMessage = nil
            answer = .installed
        }
        switch answer {
        case .installed: statuses[id] = .ready
        case .downloading: statuses[id] = .downloading(since: Date())
        case .closed, .failed: statuses[id] = .missing
        }
        return answer
    }

    /// Adds a language once it's downloaded, so closing the sheet with its X
    /// changes nothing.
    func add(_ id: String, to settings: SettingsStore) async -> Answer {
        let target = settings.target
        if await isInstalled(id, target) {
            statuses[id] = .ready
            finish(id, settings)
            return .installed
        }
        let answer = await download(id, target: target)
        switch answer {
        case .installed, .downloading: finish(id, settings)
        case .closed: awaited[id] = Date()
        case .failed: break
        }
        return answer
    }

    private func finish(_ id: String, _ settings: SettingsStore) {
        awaited[id] = nil
        settings.turnOn(id)
    }

    /// Adds languages whose download went on after the sheet was closed.
    func addFinished(to settings: SettingsStore) async {
        for (id, asked) in awaited {
            if asked.timeIntervalSinceNow < -86400 || settings.sources.contains(id) {
                awaited[id] = nil
            } else if await isInstalled(id, settings.target), awaited[id] != nil {
                finish(id, settings)
            }
        }
    }
}

extension View {
    /// Keeps the download states up to date while this view is on screen.
    func watchesDownloads() -> some View { modifier(DownloadWatcher()) }
}

private struct DownloadWatcher: ViewModifier {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var downloads = LanguageDownloads.shared

    func body(content: Content) -> some View {
        content.task(id: settings.sources + downloads.awaited.keys.sorted() + [settings.target, "\(scenePhase)"]) {
            if scenePhase == .active { await downloads.watch(settings) }
        }
    }
}

/// The languages to translate from. Only a missing download stands out.
struct SourceDownloadRows: View {
    var canRemove = false
    @ObservedObject private var downloads = LanguageDownloads.shared
    @EnvironmentObject private var settings: SettingsStore

    private var sources: [String] { settings.snapshot().sources }

    var body: some View {
        ForEach(sources, id: \.self) { id in
            HStack {
                Text(AppleLanguage.name(for: id))
                Spacer()
                switch downloads.status(of: id) {
                case .checking, .asking:
                    ProgressView()
                case .ready:
                    Text("Ready")
                        .foregroundStyle(.secondary)
                case .downloading:
                    Text("Downloading…")
                        .foregroundStyle(.secondary)
                case .unsupported:
                    Text("Not available")
                        .foregroundStyle(.secondary)
                case .missing:
                    Button("Download") {
                        Task { await downloads.download(id, target: settings.target) }
                    }
                    .buttonStyle(.bordered)
                    .disabled(downloads.isAsking)
                }
            }
        }
        .onDelete(perform: canRemove ? remove : nil)
        if let errorMessage = downloads.errorMessage {
            Text(errorMessage)
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }

    private func remove(at offsets: IndexSet) {
        let removed = offsets.map { sources[$0] }
        settings.sources.removeAll(where: removed.contains)
    }
}

/// Explains Apple's sheet, which can't be changed.
struct DownloadHint: View {
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var downloads = LanguageDownloads.shared

    private var awaited: String? {
        let names = downloads.recentlyAwaited.map { AppleLanguage.nameInSentence(for: $0) }
        return names.isEmpty ? nil : names.formatted(.list(type: .and).locale(.ofInterface))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Apple's download sheet also lists \(AppleLanguage.nameInSentence(for: settings.target)), even if you already have it. Tap either arrow once to download what's missing.")
            if let awaited {
                Text("If you started downloading \(awaited), TapGloss adds it when the download is done.")
            }
        }
    }
}

/// The languages that aren't on yet. Choosing one opens Apple's sheet if it
/// isn't downloaded.
struct AddLanguagePage: View {
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var catalog = LanguageCatalog.shared
    @ObservedObject private var downloads = LanguageDownloads.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let targetCode = AppleLanguage.code(for: settings.target)
        List {
            Section {
                ForEach(catalog.sources.filter { $0.code != targetCode && !settings.sources.contains($0.id) }) { language in
                    Button {
                        Task { await add(language.id) }
                    } label: {
                        HStack {
                            Text(language.name)
                                .foregroundStyle(Color.primary)
                            Spacer()
                            if downloads.status(of: language.id) == .asking { ProgressView() }
                        }
                    }
                    .disabled(downloads.isAsking)
                }
            } header: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("To translate into \(AppleLanguage.nameInSentence(for: settings.target)).")
                    DownloadHint()
                    if let errorMessage = downloads.errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
                .font(.footnote)
                .textCase(nil)
                .padding(.bottom, 8)
            }
        }
        .watchesDownloads()
        .navigationTitle("Add language")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add(_ id: String) async {
        switch await downloads.add(id, to: settings) {
        case .installed, .downloading: dismiss()
        case .closed, .failed: break
        }
    }
}
