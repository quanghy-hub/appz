import Foundation

/// Runs blocking work (app scan, fd child, ranking over ~100k entries) outside the caller's
/// actor, without creating detached tasks.
///
/// Injected so tests can gate an operation, or observe the thread it ran on.
public protocol SearchExecutor: Sendable {
    /// Runs `operation` off the caller's actor and returns its value.
    ///
    /// `onCancel` fires as soon as the surrounding task is cancelled (immediately when it is
    /// already cancelled), so a blocking operation that owns a child process can stop early.
    func run<T: Sendable>(
        _ operation: @escaping @Sendable () -> T,
        onCancel: @escaping @Sendable () -> Void
    ) async -> T

    /// Cancellable variant of `run`: `nil` (and `operation` never invoked) when the
    /// surrounding task was already cancelled before the operation started.
    func runCancellable<T: Sendable>(
        _ operation: @escaping @Sendable () -> T,
        onCancel: @escaping @Sendable () -> Void
    ) async -> T?
}

public extension SearchExecutor {
    func run<T: Sendable>(_ operation: @escaping @Sendable () -> T) async -> T {
        await run(operation, onCancel: {})
    }

    /// Like `run`, but bails out with `nil` — without invoking `operation` — when the
    /// surrounding task is already cancelled before the operation starts. Executors that
    /// dispatch (`DispatchSearchExecutor`) override this to also skip work queued before
    /// cancellation landed; the default keeps the plain `run` contract for other conformers.
    func runCancellable<T: Sendable>(
        _ operation: @escaping @Sendable () -> T,
        onCancel: @escaping @Sendable () -> Void
    ) async -> T? {
        guard !Task.isCancelled else {
            onCancel()
            return nil
        }
        return await run(operation, onCancel: onCancel)
    }

    func runCancellable<T: Sendable>(_ operation: @escaping @Sendable () -> T) async -> T? {
        await runCancellable(operation, onCancel: {})
    }
}
