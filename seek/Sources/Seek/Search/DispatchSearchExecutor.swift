import Foundation

/// Default executor: a cooperative-pool thread, never the caller's actor.
///
/// The operation is started from a concurrent queue and its value handed back through a
/// continuation, so a multi-second fd run can never block the main actor. The concrete
/// executor stays in the app target; `SeekCore` owns only the `SearchExecutor` protocol.
struct DispatchSearchExecutor: SearchExecutor {
    static let shared = DispatchSearchExecutor()

    func run<T: Sendable>(
        _ operation: @escaping @Sendable () -> T,
        onCancel: @escaping @Sendable () -> Void
    ) async -> T {
        // Legacy non-optional contract (kept for existing callers/doubles): a task cancelled
        // before dispatch still has to produce a `T`, so fall back to running the operation.
        await runCancellable(operation, onCancel: onCancel) ?? operation()
    }

    func runCancellable<T: Sendable>(
        _ operation: @escaping @Sendable () -> T,
        onCancel: @escaping @Sendable () -> Void
    ) async -> T? {
        // Already cancelled: never queue (let alone run) the operation.
        guard !Task.isCancelled else {
            onCancel()
            return nil
        }
        let box = CancellationFlag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    // Cancelled while queued: skip the (potentially seconds-long) operation.
                    if box.isCancelled {
                        continuation.resume(returning: nil)
                    } else {
                        continuation.resume(returning: operation())
                    }
                }
            }
        } onCancel: {
            box.cancel()
            onCancel()
        }
    }
}

/// Thread-safe one-way flag shared between the cancellation handler and the dispatched block.
private final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}
