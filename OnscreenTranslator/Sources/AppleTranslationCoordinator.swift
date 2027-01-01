import SwiftUI
import Translation

/// Bridge between non-UI code (`AppleTranslationService`) and SwiftUI's
/// `.translationTask` lifecycle.
///
/// `TranslationSession` is bound to the `.translationTask` closure scope. The
/// framework asserts (fatal error: *"Attempted to use TranslationSession after
/// the view it was attached to has disappeared"*) if you store the session and
/// call `translations(from:)` outside the closure. So the coordinator does
/// **all** of the translation work inside the closure and only hands back the
/// already-collected `[Response]`.
///
/// Usage:
/// 1. The app attaches `mountAppleTranslationHost()` to its root view.
/// 2. `AppleTranslationService.translateBatch(configuration:requests:prepare:)`
///    sets the coordinator's pending job. SwiftUI invalidates the modifier,
///    `.translationTask` fires, the task closure runs `prepareTranslation()`
///    (if requested) and `session.translations(from:)`, then resumes the
///    continuation with the responses (or any error).
@MainActor
final class AppleTranslationCoordinator: ObservableObject {
    static let shared = AppleTranslationCoordinator()

    /// Whether the host view is on screen. The app sets this; the share screen
    /// has no host and only uses languages that are already downloaded.
    var isHostVisible: () -> Bool = { false }

    @Published fileprivate var configuration: TranslationSession.Configuration?

    fileprivate struct PendingJob {
        let id: UUID
        let requests: [TranslationSession.Request]
        let prepare: Bool
        let continuation: CheckedContinuation<[TranslationSession.Response], Error>
    }
    fileprivate var pending: PendingJob?

    private init() {}

    /// Run a batch of translation requests through SwiftUI's `.translationTask`.
    /// Returns the framework's responses, or throws whatever the framework
    /// threw. Serialized — one batch at a time, which matches the way
    /// `AppleTranslationService.translate` actually drives it. Cancelling
    /// drops a job that SwiftUI hasn't picked up yet.
    func translateBatch(
        configuration: TranslationSession.Configuration,
        requests: [TranslationSession.Request],
        prepare: Bool
    ) async throws -> [TranslationSession.Response] {
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                pending = PendingJob(id: id, requests: requests, prepare: prepare, continuation: cont)
                // Force a value change so SwiftUI re-fires `.translationTask` even
                // when the new configuration is value-equal to the last one.
                self.configuration = nil
                DispatchQueue.main.async { [weak self] in
                    guard self?.pending?.id == id else { return }
                    self?.configuration = configuration
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancelPendingJob(id: id) }
        }
    }

    private func cancelPendingJob(id: UUID) {
        guard let job = pending, job.id == id else { return }
        pending = nil
        configuration = nil
        job.continuation.resume(throwing: CancellationError())
    }

    fileprivate func runPendingJob(with session: TranslationSession) async {
        guard let job = pending else { return }
        pending = nil
        do {
            if job.prepare {
                try await session.prepareTranslation()
            }
            // No requests means the job was only a language download.
            let responses = job.requests.isEmpty ? [] : try await session.translations(from: job.requests)
            job.continuation.resume(returning: responses)
        } catch {
            job.continuation.resume(throwing: error)
        }
        // Drop the configuration so the next job's `requestSession` toggle
        // produces a clear identity change.
        configuration = nil
    }
}

/// Modifier the app attaches once to its root view. The Color.clear sits
/// inside the real SwiftUI hierarchy where `.translationTask` is happy to run.
struct AppleTranslationHostModifier: ViewModifier {
    @ObservedObject var coordinator: AppleTranslationCoordinator

    func body(content: Content) -> some View {
        content.background(
            Color.clear
                .frame(width: 0, height: 0)
                .translationTask(coordinator.configuration) { session in
                    await coordinator.runPendingJob(with: session)
                }
        )
    }
}

extension View {
    /// Mount the Apple Translation host inside the app's view hierarchy.
    func mountAppleTranslationHost() -> some View {
        modifier(AppleTranslationHostModifier(coordinator: .shared))
    }
}
