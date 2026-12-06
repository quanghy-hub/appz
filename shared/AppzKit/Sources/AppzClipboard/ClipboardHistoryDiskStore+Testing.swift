import Foundation

public extension ClipboardHistoryDiskStore {
    var simulateImageWriteFailure: Bool {
        get {
            pendingLock.lock()
            defer { pendingLock.unlock() }
            return _simulateImageWriteFailure
        }
        set {
            pendingLock.lock()
            defer { pendingLock.unlock() }
            _simulateImageWriteFailure = newValue
        }
    }

    func waitForWriteToComplete() {
        ioQueue.sync {}
    }

    func suspendIOQueueForTesting() {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        guard !isQueueSuspended else { return }
        ioQueue.suspend()
        isQueueSuspended = true
    }

    func resumeIOQueueForTesting() {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        guard isQueueSuspended else { return }
        ioQueue.resume()
        isQueueSuspended = false
    }
}
