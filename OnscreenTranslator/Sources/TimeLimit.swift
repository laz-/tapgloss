import Foundation

/// Run `operation`, but give up after `seconds` even if it ignores
/// cancellation. A task group can't do this: it waits for every child to
/// finish before it returns, so one stuck child defeats the timeout.
/// The abandoned operation is cancelled and its late result is discarded.
func withTimeLimit<T: Sendable>(
    seconds: Double,
    onTimeout: @escaping @Sendable () -> Error = { CancellationError() },
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    let race = FirstResult<T>()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { continuation in
            race.start(continuation)
            race.track(Task {
                do {
                    race.finish(.success(try await operation()))
                } catch {
                    race.finish(.failure(error))
                }
            })
            race.track(Task {
                try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
                race.finish(.failure(onTimeout()))
            })
        }
    } onCancel: {
        race.finish(.failure(CancellationError()))
    }
}

/// Resumes a continuation with whichever result arrives first.
private final class FirstResult<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var result: Result<T, Error>?
    private var tasks: [Task<Void, Never>] = []

    func start(_ continuation: CheckedContinuation<T, Error>) {
        lock.lock()
        if let result {
            lock.unlock()
            continuation.resume(with: result)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func track(_ task: Task<Void, Never>) {
        lock.lock()
        let finished = result != nil
        if !finished { tasks.append(task) }
        lock.unlock()
        if finished { task.cancel() }
    }

    func finish(_ result: Result<T, Error>) {
        lock.lock()
        guard self.result == nil else {
            lock.unlock()
            return
        }
        self.result = result
        let continuation = self.continuation
        self.continuation = nil
        let tasks = self.tasks
        self.tasks = []
        lock.unlock()
        tasks.forEach { $0.cancel() }
        continuation?.resume(with: result)
    }
}

/// Call `attempt` until it returns a value, waiting `delays[n]` seconds after
/// failure n. Stops early when the next wait would pass `deadline`, and
/// rethrows the last error.
func retrying<T>(
    delays: [Double],
    until deadline: Date,
    isolation: isolated (any Actor)? = #isolation,
    attempt: () async throws -> T
) async throws -> T {
    var remaining = delays[...]
    while true {
        do {
            return try await attempt()
        } catch {
            guard let delay = remaining.popFirst(),
                  Date().addingTimeInterval(delay) < deadline else { throw error }
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
    }
}
