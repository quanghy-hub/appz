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
}

public extension SearchExecutor {
    func run<T: Sendable>(_ operation: @escaping @Sendable () -> T) async -> T {
        await run(operation, onCancel: {})
    }
}
