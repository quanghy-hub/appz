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
