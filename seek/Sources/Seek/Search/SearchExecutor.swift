import Foundation

/// Runs blocking work (app scan, fd child, ranking over ~100k entries) outside the caller's
/// actor, without creating detached tasks.
///
/// Injected so tests can gate an operation, or observe the thread it ran on.
protocol SearchExecutor: Sendable {
    /// Runs `operation` off the caller's actor and returns its value.
    ///
    /// `onCancel` fires as soon as the surrounding task is cancelled (immediately when it is
    /// already cancelled), so a blocking operation that owns a child process can stop early.
    func run<T: Sendable>(
        _ operation: @escaping @Sendable () -> T,
        onCancel: @escaping @Sendable () -> Void
    ) async -> T
}

extension SearchExecutor {
    func run<T: Sendable>(_ operation: @escaping @Sendable () -> T) async -> T {
        await run(operation, onCancel: {})
    }
}

/// Default executor: a cooperative-pool thread, never the caller's actor.
///
/// The operation is started from a concurrent queue and its value handed back through a
/// continuation, so a multi-second fd run can never block the main actor.
struct DispatchSearchExecutor: SearchExecutor {
    static let shared = DispatchSearchExecutor()

    func run<T: Sendable>(
        _ operation: @escaping @Sendable () -> T,
        onCancel: @escaping @Sendable () -> Void
    ) async -> T {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: operation())
                }
            }
        } onCancel: {
            onCancel()
        }
    }
}
