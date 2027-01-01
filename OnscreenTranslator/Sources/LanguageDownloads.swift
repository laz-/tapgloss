import SwiftUI

/// Whether Apple's translation languages are on this iPhone, for the languages
/// the user translates from.
@MainActor
final class LanguageDownloads: ObservableObject {
    enum Status {
        case checking, ready, missing, downloading, unsupported
    }

    @Published private(set) var statuses: [String: Status] = [:]
    @Published private(set) var errorMessage: String?
    private var checkedTarget = ""
    /// A language that was just added. Its download starts without another tap.
    private var added: String?

    func status(of code: String) -> Status { statuses[code] ?? .checking }

    /// iOS can only show one download prompt at a time.
    var isDownloading: Bool { statuses.values.contains(.downloading) }

    func downloadWhenMissing(_ code: String) { added = code }

    /// Keeps the statuses right while they're on screen. iOS can call an
    /// installed language missing while its translation service starts, so a
    /// download is only offered after several checks agree. Checking goes on
    /// after that, to notice languages that finish downloading or arrive some
    /// other way.
    func watch(_ sources: [String], target: String) async {
        if checkedTarget != target {
            checkedTarget = target
            statuses = statuses.filter { $0.value == .downloading }
        }
        var checks = 0
        while !Task.isCancelled {
            checks += 1
            for code in sources where statuses[code] != .downloading {
                let result = await check(code, target: target)
                // A download may have started in the meantime.
                guard !Task.isCancelled, statuses[code] != .downloading else { continue }
                if result == .ready || checks >= 4 { update(code, result, target: target) }
            }
            if sources.allSatisfy({ statuses[$0] == .ready }) { return }
            try? await Task.sleep(for: .seconds(checks < 4 ? 0.7 : 3))
        }
    }

    private func update(_ code: String, _ status: Status, target: String) {
        if statuses[code] != status { statuses[code] = status }
        guard code == added, !isDownloading else { return }
        added = nil
        // Apart from `watch`, which stops when the screen changes.
        if status == .missing { Task { await download(code, target: target) } }
    }

    private func check(_ code: String, target: String) async -> Status {
        if await AppleTranslationService.isInstalled(source: code, target: target) { return .ready }
        return await AppleTranslationService.canTranslate(source: code, target: target) ? .missing : .unsupported
    }

    func download(_ code: String, target: String) async {
        guard !isDownloading else { return }
        errorMessage = nil
        statuses[code] = .downloading
        do {
            try await AppleTranslationService().download(source: code, target: target)
        } catch let error where error is CancellationError || (error as? CocoaError)?.code == .userCancelled {
            // Closing Apple's download sheet isn't a failure.
        } catch {
            errorMessage = "\(SupportedLanguage.promptName(forCode: code)) didn't download. \(error.localizedDescription)"
        }
        let result = await check(code, target: target)
        if result == .ready { errorMessage = nil }
        statuses[code] = result
    }
}

extension View {
    /// Keeps `downloads` up to date while this view is on screen.
    func watchesDownloads(_ downloads: LanguageDownloads) -> some View {
        modifier(DownloadWatcher(downloads: downloads))
    }
}

private struct DownloadWatcher: ViewModifier {
    let downloads: LanguageDownloads
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let sources = settings.snapshot().sourceLanguages
        content.task(id: sources + [settings.targetLanguageCode, "\(scenePhase)"]) {
            if scenePhase == .active { await downloads.watch(sources, target: settings.targetLanguageCode) }
        }
    }
}

/// The languages to translate from, each with what its download needs. Only a
/// missing download stands out.
struct SourceDownloadRows: View {
    @ObservedObject var downloads: LanguageDownloads
    var canRemove = false
    @EnvironmentObject private var settings: SettingsStore

    private var sources: [String] { settings.snapshot().sourceLanguages }

    var body: some View {
        ForEach(sources, id: \.self) { code in
            HStack {
                Text(SupportedLanguage.promptName(forCode: code))
                Spacer()
                switch downloads.status(of: code) {
                case .checking, .downloading:
                    ProgressView()
                case .ready:
                    Text("Ready")
                        .foregroundStyle(.secondary)
                case .unsupported:
                    Text("Not available")
                        .foregroundStyle(.secondary)
                case .missing:
                    Button("Download") {
                        Task { await downloads.download(code, target: settings.targetLanguageCode) }
                    }
                    .buttonStyle(.bordered)
                    .disabled(downloads.isDownloading)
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
        settings.sourceLanguageCodes.removeAll(where: removed.contains)
    }
}

/// The languages that aren't on yet. Choosing one adds it and goes back.
struct AddLanguagePage: View {
    let onAdd: (String) -> Void
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var catalog = LanguageCatalog.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(catalog.sources.filter {
            $0.code != settings.targetLanguageCode && !settings.sourceLanguageCodes.contains($0.code)
        }) { language in
            Button {
                settings.turnOn(language.code)
                onAdd(language.code)
                dismiss()
            } label: {
                Text(language.displayName)
                    .foregroundStyle(Color.primary)
            }
        }
        .navigationTitle("Add language")
        .navigationBarTitleDisplayMode(.inline)
    }
}
