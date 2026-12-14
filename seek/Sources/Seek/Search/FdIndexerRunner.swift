import Foundation

#if canImport(Darwin)
    import Darwin
#endif

extension FdIndexer {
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
        maxDepth: Int = FdIndexer.defaultMaxDepth,
        maxEntries: Int = FdIndexer.defaultMaxEntries,
        excludedNames: Set<String> = FdIndexer.defaultExcludedNames,
        executable: URL? = FdIndexer.executableURL(),
        timeout: TimeInterval = FdIndexer.defaultTimeout,
        executor: SearchExecutor = DispatchSearchExecutor.shared
    ) async -> FolderScanResult? {
        guard let executable else { return nil }
        let normalized = normalizedRoots(roots)
        guard !normalized.isEmpty else {
            return FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
        }
        // One fd run per root, each with its own `--max-results` cap: a single global cap
        // lets an early root starve every later root. Runners already enforce the per-run
        // record cap, so assembly below is uncapped (`Int.max`).
        var allRecords: [String] = []
        var anyTruncated = false
        var firstFailure: FolderScanFailure?
        var diagnosticsParts: [String] = []
        for root in normalized {
            guard !Task.isCancelled else {
                if firstFailure == nil { firstFailure = .cancelled }
                break
            }
            let args = arguments(
                roots: [root],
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
            guard let output = await executor.runCancellable({
                runner.run()
            }, onCancel: {
                runner.cancel()
            }) else {
                // Cancelled before this root's fd ever ran: report an empty failure so the
                // caller keeps any previous good index instead of a root-only stub.
                return FolderScanResult(entries: [], truncated: false, unreadableRoots: [], failure: .cancelled)
            }
            allRecords.append(contentsOf: output.records)
            anyTruncated = anyTruncated || output.truncated
            if firstFailure == nil {
                firstFailure = output.failure
            }
            if let diagnostics = output.diagnostics, !diagnostics.isEmpty {
                diagnosticsParts.append(diagnostics)
            }
        }
        return result(
            records: allRecords,
            roots: normalized,
            maxEntries: Int.max,
            truncated: anyTruncated,
            failure: firstFailure,
            diagnostics: diagnosticsParts.isEmpty ? nil : diagnosticsParts.joined(separator: "\n")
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
    /// A single offset cursor walks `pending`; the consumed prefix is dropped once per chunk
    /// instead of copying the remaining `Data` for every record.
    private func readRecords(from handle: FileHandle) -> (records: [String], truncated: Bool) {
        var records: [String] = []
        var truncated = false
        var pending = Data()
        var cursor = pending.startIndex
        stream: while true {
            let chunk = handle.availableData
            if chunk.isEmpty {
                break
            }
            pending.append(chunk)
            while let nul = pending[cursor...].firstIndex(of: 0) {
                let record = pending[cursor ..< nul]
                cursor = pending.index(after: nul)
                guard let text = String(bytes: record, encoding: .utf8), !text.isEmpty else { continue }
                records.append(text)
                if records.count >= maxEntries {
                    truncated = true
                    break stream
                }
            }
            if cursor > pending.startIndex {
                pending.removeSubrange(pending.startIndex ..< cursor)
                cursor = pending.startIndex
            }
        }
        return (records, truncated)
    }
}
