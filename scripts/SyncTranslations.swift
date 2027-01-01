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

/// Translates every text again, so one macOS version made all of a language's
/// answers. One language pair at a time: SwiftUI hands over a session that may ask to
/// download languages, and then the texts are translated.
struct SyncView: View {
    struct Job {
        let source: String, target: String, texts: [String]
    }

    @State private var jobs: [Job] = []
    @State private var configuration: TranslationSession.Configuration?
    @State private var saved = SavedTranslations(translations: [:])
    @State private var failed = false

    /// Not an argument: an app started with a path in its arguments takes it for
    /// a document to open, and shows no window.
    private let file = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SAVED_TRANSLATIONS"]!)

    var body: some View {
        Text(jobs.first.map { "Translating \($0.source) to \($0.target)…" } ?? "Starting…")
            .frame(width: 420, height: 260)
            .onAppear(perform: start)
            .translationTask(configuration) { session in
                guard let job = jobs.first else { return }
                do {
                    try await download(job, session)
                    record(try await translate(job, session), for: job)
                } catch {
                    failed = true
                    print("\(job.source) to \(job.target) failed: \(error)")
                }
                jobs.removeFirst()
                next()
            }
    }

    private func start() {
        do {
            saved = try JSONDecoder().decode(SavedTranslations.self, from: Data(contentsOf: file))
        } catch {
            print("Couldn't read \(file.path): \(error)")
            exit(1)
        }
        for (target, languages) in saved.translations.sorted(by: { $0.key < $1.key }) {
            for (source, recording) in languages.sorted(by: { $0.key < $1.key }) {
                let texts = recording.phrases.keys.sorted()
                if !texts.isEmpty { jobs.append(Job(source: source, target: target, texts: texts)) }
            }
        }
        next()
    }

    private func next() {
        guard let job = jobs.first else { exit(failed ? 1 : 0) }
        print("\(job.source) to \(job.target): \(job.texts.count) texts")
        configuration = .init(
            source: Locale.Language(identifier: job.source), target: Locale.Language(identifier: job.target)
        )
    }

    /// Asks for the languages until they are there. The prompt can fail to show
    /// while the one before it is still closing, and closing it leaves the
    /// download running.
    private func download(_ job: Job, _ session: TranslationSession) async throws {
        let source = Locale.Language(identifier: job.source), target = Locale.Language(identifier: job.target)
        let deadline = Date().addingTimeInterval(600)
        var asked = false
        while await LanguageAvailability().status(from: source, to: target) != .installed {
            guard Date() < deadline else {
                throw CocoaError(.userCancelled, userInfo: [NSLocalizedDescriptionKey: "the languages weren't downloaded"])
            }
            if !asked {
                let start = Date()
                try? await session.prepareTranslation()
                asked = Date().timeIntervalSince(start) > 2
                if asked { print("Waiting for \(job.source) and \(job.target) to download…") }
            }
            try await Task.sleep(for: .seconds(2))
        }
    }

    private func translate(_ job: Job, _ session: TranslationSession) async throws -> [TranslationSession.Response] {
        let requests = job.texts.map { TranslationSession.Request(sourceText: $0, clientIdentifier: $0) }
        #if compiler(>=6.2)
        // The kind of session the app uses.
        if #available(macOS 26.0, *) {
            let direct = TranslationSession(
                installedSource: Locale.Language(identifier: job.source), target: Locale.Language(identifier: job.target)
            )
            return try await direct.translations(from: requests)
        }
        #endif
        return try await session.translations(from: requests)
    }

    /// Saved after every language, so a later failure loses nothing.
    private func record(_ responses: [TranslationSession.Response], for job: Job) {
        var recording = saved.translations[job.target]![job.source]!
        for response in responses {
            recording.phrases[response.sourceText] = .some(response.targetText)
        }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        recording.recordedOn = day.string(from: Date())
        recording.recordedWith = "macOS " + ProcessInfo.processInfo.operatingSystemVersionString
        saved.translations[job.target]![job.source] = recording
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try (encoder.encode(saved) + Data("\n".utf8)).write(to: file, options: .atomic)
            print("\(job.source) to \(job.target): saved \(responses.count)")
        } catch {
            failed = true
            print("Couldn't save \(file.path): \(error)")
        }
    }
}
