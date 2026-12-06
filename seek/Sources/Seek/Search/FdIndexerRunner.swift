import Foundation

#if canImport(Darwin)
    import Darwin
#endif

extension FdIndexer {
    /// Default blocking runner. Used by `scan(roots:run:)`; not cancellation aware
    /// (use `scanAsync` for that) but still terminates fd after `timeout`.
    static func runProcess(executable: URL, arguments: [String], maxEntries: Int) throws -> FdRunOutput {
        let runner = FdRunner(
            executable: executable,
            arguments: arguments,
            maxEntries: maxEntries,
            timeout: defaultTimeout
        )
        return runner.run()
    }

    // MARK: - Asynchronous, cancellable scan

    /// Streams fd output and terminates the child process when the surrounding task is
    /// cancelled — the view model can therefore always stop a scan it started.
    ///
    /// The blocking `FdRunner.run()` never touches the caller's actor: it is handed to the
    /// injected executor (no detached task), which also reports cancellation so the child can
    /// be terminated.
    ///
    /// - Returns: `nil` only when fd is unavailable; otherwise a result that may carry a
    ///   `FolderScanFailure` (timeout, crash, cancellation) plus the partial entries.
    static func scanAsync(
        roots: [URL],
        maxDepth: Int = 7,
        maxEntries: Int = 100_000,
        excludedNames: Set<String> = FolderIndexer.defaultExcludedNames,
        executable: URL? = FdIndexer.executableURL(),
        timeout: TimeInterval = FdIndexer.defaultTimeout,
        executor: SearchExecutor = DispatchSearchExecutor.shared
    ) async -> FolderScanResult? {
        guard let executable else { return nil }
        let normalized = normalizedRoots(roots)
        guard !normalized.isEmpty else {
            return FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
        }
        let args = arguments(
            roots: normalized,
            maxDepth: maxDepth,
            maxResults: maxEntries,
            excludedNames: excludedNames
        )
        let runner = FdRunner(
            executable: executable,
            arguments: args,
            maxEntries: maxEntries,
            timeout: timeout
        )
        let output = await executor.run {
            runner.run()
        } onCancel: {
            runner.cancel()
        }
        return result(
            records: output.records,
            roots: normalized,
            maxEntries: maxEntries,
            truncated: output.truncated,
            failure: output.failure,
            diagnostics: output.diagnostics
        )
    }
}

// MARK: - FdRunner

/// One fd run: owns the `Process`, streams stdout with a hard result cap, captures a bounded
/// amount of stderr, and turns a cancellation (or the watchdog) into `terminate` → SIGKILL.
final class FdRunner: @unchecked Sendable {
    private let executable: URL
    private let arguments: [String]
    private let maxEntries: Int
    private let timeout: TimeInterval

    private let lock = NSLock()
    private var process: Process?
    private var stopReason: FolderScanFailure?
    private var isCancelled = false

    init(executable: URL, arguments: [String], maxEntries: Int, timeout: TimeInterval) {
        self.executable = executable
        self.arguments = arguments
        self.maxEntries = maxEntries
        self.timeout = timeout
    }

    /// Safe to call from any thread and more than once.
    func cancel() {
        requestStop(.cancelled, cancelled: true)
    }

    private func requestStop(_ reason: FolderScanFailure, cancelled: Bool = false) {
        lock.lock()
        if stopReason == nil {
            stopReason = reason
        }
        if cancelled {
            isCancelled = true
        }
        let running = process
        lock.unlock()

        guard let running, running.isRunning else { return }
        Self.terminate(running)
    }

    private static func terminate(_ process: Process) {
        let pid = process.processIdentifier
        process.terminate() // SIGTERM first
        DispatchQueue.global().asyncAfter(deadline: .now() + FdIndexer.killGrace) { [weak process] in
            guard let process, process.isRunning else { return }
            kill(pid, SIGKILL)
        }
    }

    func run() -> FdRunOutput {
        lock.lock()
        let alreadyCancelled = isCancelled
        lock.unlock()
        if alreadyCancelled {
            return FdRunOutput(failure: .cancelled)
        }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        lock.lock()
        if isCancelled {
            lock.unlock()
            return FdRunOutput(failure: .cancelled)
        }
        self.process = process
        lock.unlock()

        let diagnostics = BoundedDiagnostics(limit: FdIndexer.diagnosticsLimit)
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            diagnostics.append(data)
        }

        do {
            try process.run()
        } catch {
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            lock.lock()
            self.process = nil
            lock.unlock()
            return FdRunOutput(failure: .launchFailed(error.localizedDescription))
        }

        let watchdog = DispatchWorkItem { [weak self] in
            self?.requestStop(.timedOut)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)

        let (records, truncated) = readRecords(from: stdoutPipe.fileHandleForReading)

        watchdog.cancel()
        if truncated {
            // The cap was reached: stop fd instead of letting it run to completion.
            Self.terminate(process)
        }
        process.waitUntilExit()
        stderrPipe.fileHandleForReading.readabilityHandler = nil

        lock.lock()
        let reason = stopReason
        self.process = nil
        lock.unlock()

        var failure = reason
        if failure == nil, !truncated, process.terminationStatus != 0 {
            failure = .failed(status: process.terminationStatus)
        }
        return FdRunOutput(
            records: records,
            truncated: truncated,
            failure: failure,
            diagnostics: diagnostics.value
        )
    }

    /// Drains NUL-separated fd stdout, stopping as soon as `maxEntries` records are collected.
    private func readRecords(from handle: FileHandle) -> (records: [String], truncated: Bool) {
        var records: [String] = []
        var truncated = false
        var pending = Data()
        stream: while true {
            let chunk = handle.availableData
            if chunk.isEmpty {
                break
            }
            pending.append(chunk)
            while let nul = pending.firstIndex(of: 0) {
                let record = pending[pending.startIndex ..< nul]
                pending = Data(pending[pending.index(after: nul)...])
                guard let text = String(bytes: record, encoding: .utf8), !text.isEmpty else { continue }
                records.append(text)
                if records.count >= maxEntries {
                    truncated = true
                    break stream
                }
            }
        }
        return (records, truncated)
    }
}
