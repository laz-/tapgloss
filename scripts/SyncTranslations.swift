// Built and run by scripts/sync-translations.
import AppKit
import SwiftUI
import Translation

struct SavedTranslations: Codable {
    struct Recording: Codable {
        var recordedOn: String?
        var recordedWith: String?
        var phrases: [String: String?]
    }
    var translations: [String: [String: Recording]]
}

@main
struct SyncApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup("TapGloss Sync") { SyncView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        setlinebuf(stdout)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// Translates every text of one language again, so that one macOS version made
/// all of its answers. SwiftUI hands over a session that may ask to download
/// the language.
struct SyncView: View {
    struct Job {
        let source: String, target: String, texts: [String]
    }

    @State private var job: Job?
    @State private var configuration: TranslationSession.Configuration?
    @State private var saved = SavedTranslations(translations: [:])

    /// Not arguments: an app started with a path in its arguments takes it for
    /// a document to open, and shows no window.
    private let environment = ProcessInfo.processInfo.environment
    private var file: URL { URL(fileURLWithPath: environment["SAVED_TRANSLATIONS"]!) }

    var body: some View {
        Text(job.map { "Translating \($0.source) to \($0.target)…" } ?? "Starting…")
            .frame(width: 420, height: 260)
            .onAppear(perform: start)
            .translationTask(configuration) { session in
                // Returns when the prompt closes. `translateOnceInstalled`
                // doesn't wait for that, because it can stay open.
                try? await session.prepareTranslation()
            }
    }

    private func start() {
        let source = environment["SOURCE_LANGUAGE"]!, target = environment["TARGET_LANGUAGE"]!
        do {
            saved = try JSONDecoder().decode(SavedTranslations.self, from: Data(contentsOf: file))
        } catch {
            fail("Couldn't read \(file.path): \(error)")
        }
        let job = Job(source: source, target: target, texts: saved.translations[target]![source]!.phrases.keys.sorted())
        self.job = job
        print("\(source) to \(target): \(job.texts.count) texts")
        Task { await translateOnceInstalled(job) }
    }
    private func translateOnceInstalled(_ job: Job) async {
        let source = Locale.Language(identifier: job.source), target = Locale.Language(identifier: job.target)
        let deadline = Date().addingTimeInterval(240)
        while await LanguageAvailability().status(from: source, to: target) != .installed {
            if configuration == nil { configuration = .init(source: source, target: target) }
            if Date() > deadline { fail("\(job.source) to \(job.target): not downloaded after 4 minutes") }
            try? await Task.sleep(for: .seconds(1))
        }
        do {
            // The kind of session the app uses.
            let session = TranslationSession(installedSource: source, target: target)
            let requests = job.texts.map { TranslationSession.Request(sourceText: $0, clientIdentifier: $0) }
            try save(try await session.translations(from: requests), for: job)
            exit(0)
        } catch {
            fail("\(job.source) to \(job.target) failed: \(error)")
        }
    }

    private func save(_ responses: [TranslationSession.Response], for job: Job) throws {
        var recording = saved.translations[job.target]![job.source]!
        for response in responses {
            recording.phrases[response.sourceText] = .some(response.targetText)
        }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        recording.recordedOn = day.string(from: Date())
        recording.recordedWith = "macOS " + ProcessInfo.processInfo.operatingSystemVersionString
            .replacingOccurrences(of: "Version ", with: "")
        saved.translations[job.target]![job.source] = recording
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try (encoder.encode(saved) + Data("\n".utf8)).write(to: file, options: .atomic)
        print("\(job.source) to \(job.target): saved \(responses.count)")
    }

    private func fail(_ message: String) -> Never {
        print(message)
        exit(1)
    }
}
