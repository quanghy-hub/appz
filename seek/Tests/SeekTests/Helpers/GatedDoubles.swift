import Foundation

/// A folder scanner that can be held open, counting how many scans started.
final class GatedFolderScanner: @unchecked Sendable {
    private let lock = NSLock()
    private var startedCount = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    var started: Int {
        locked { startedCount }
    }

    func scan(_: [URL]) async -> FolderScanResult {
        locked { startedCount += 1 }
        await withCheckedContinuation { continuation in
            locked { waiters.append(continuation) }
        }
        return FolderScanResult(
            entries: [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/tmp/repo"))],
            truncated: false,
            unreadableRoots: []
        )
    }

    /// Resumes every scan waiting on the gate.
    func release() {
        let pending = locked { () -> [CheckedContinuation<Void, Never>] in
            let pending = waiters
            waiters = []
            return pending
        }
        for continuation in pending {
            continuation.resume()
        }
    }
}

/// An executor whose operations wait for `release()`, and which records how many operations
/// started and how many of them were cancelled.
final class GatedSearchExecutor: SearchExecutor, @unchecked Sendable {
    private let lock = NSLock()
    private var startedCount = 0
    private var cancelledCount = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    var started: Int {
        locked { startedCount }
    }

    var cancelled: Int {
        locked { cancelledCount }
    }

    func run<T: Sendable>(
        _ operation: @escaping @Sendable () -> T,
        onCancel: @escaping @Sendable () -> Void
    ) async -> T {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                locked {
                    startedCount += 1
                    waiters.append(continuation)
                }
            }
        } onCancel: {
            locked { cancelledCount += 1 }
            onCancel()
        }
        return operation()
    }

    /// Resumes every operation waiting on the gate (cancelled ones included, so they can
    /// still try to publish and prove they are ignored).
    func release() {
        let pending = locked { () -> [CheckedContinuation<Void, Never>] in
            let pending = waiters
            waiters = []
            return pending
        }
        for continuation in pending {
            continuation.resume()
        }
    }
}
