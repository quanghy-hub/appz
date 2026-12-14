import Foundation

extension ClipboardHistoryDiskStore {
    /// Internal always-on accessor used by release code paths.
    var isSimulatedImageWriteFailure: Bool {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        return _simulateImageWriteFailure
    }

    func setSimulatedImageWriteFailure(_ value: Bool) {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        _simulateImageWriteFailure = value
    }

    /// Synchronously drains all queued IO work (image writes before manifest writes, sweeps, staged deletions).
    /// Safe to call from termination handlers; a no-op when already on the IO queue.
    public func drainPendingWrites() {
        guard DispatchQueue.getSpecific(key: ioQueueSpecificKey) == nil else { return }
        pendingLock.lock()
        let wasSuspended = isQueueSuspended
        if wasSuspended { isQueueSuspended = false }
        pendingLock.unlock()
        if wasSuspended { ioQueue.resume() }
        ioQueue.sync {}
    }

    func waitForIOQueueToDrain() {
        drainPendingWrites()
    }

    func suspendIOQueue() {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        guard !isQueueSuspended else { return }
        ioQueue.suspend()
        isQueueSuspended = true
    }

    func resumeIOQueue() {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        guard isQueueSuspended else { return }
        ioQueue.resume()
        isQueueSuspended = false
    }
}

#if DEBUG
    public extension ClipboardHistoryDiskStore {
        var simulateImageWriteFailure: Bool {
            get { isSimulatedImageWriteFailure }
            set { setSimulatedImageWriteFailure(newValue) }
        }

        func waitForWriteToComplete() {
            waitForIOQueueToDrain()
        }

        func suspendIOQueueForTesting() {
            suspendIOQueue()
        }

        func resumeIOQueueForTesting() {
            resumeIOQueue()
        }
    }
#endif
