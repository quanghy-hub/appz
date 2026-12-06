import Foundation
import os

protocol AppleScriptRunning: Sendable {
    /// Synchronous entry point (blocks the calling thread). Prefer `runAsync(script:timeout:)`.
    func run(script: String) throws -> String
    /// Async entry point: runs the script on the shared serial executor without blocking a cooperative thread.
    /// Supports cancellation (`CancellationError`) and an optional execution timeout.
    func runAsync(script: String, timeout: TimeInterval?) async throws -> String
}

extension AppleScriptRunning {
    func runAsync(script: String, timeout: TimeInterval?) async throws -> String {
        try await AppleScriptSerialExecutor.shared.executeAsync(timeout: timeout) { [self] in
            try run(script: script)
        }
    }
}

struct OsaScriptRunner: AppleScriptRunning {
    /// Executable URL for the osascript binary (injectable for tests).
    let executableURL: URL
    /// Extra arguments prepended before the script argument (injectable for tests).
    let extraArguments: [String]
    /// Timeout for osascript execution to prevent indefinite blocking on hung scripts.
    let timeoutSeconds: TimeInterval

    init(
        executableURL: URL = URL(fileURLWithPath: "/usr/bin/osascript"),
        extraArguments: [String] = ["-e"],
        timeoutSeconds: TimeInterval = 8.0
    ) {
        self.executableURL = executableURL
        self.extraArguments = extraArguments
        self.timeoutSeconds = timeoutSeconds
    }

    func run(script: String) throws -> String {
        let process = Process()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.executableURL = executableURL
        process.arguments = extraArguments + [script]
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        // Use asynchronous reading to avoid pipe buffer deadlock (64 KB limit).
        let outputData = LockedData()
        let errorData = LockedData()

        // Semaphore is signalled exactly once from the termination handler.
        let doneSemaphore = DispatchSemaphore(value: 0)

        // Readability handlers accumulate data; EOF is detected when availableData is empty.
        let outputGroup = DispatchGroup()
        let errorGroup = DispatchGroup()
        outputGroup.enter()
        errorGroup.enter()
        // A DispatchGroup crashes on an unbalanced leave(); a handler already in flight when the timeout path tears
        // down could leave a second time, so every leave goes through a once-only wrapper.
        let outputLeave = OnceGroupLeave(outputGroup)
        let errorLeave = OnceGroupLeave(errorGroup)

        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                outputPipe.fileHandleForReading.readabilityHandler = nil
                outputLeave.leave()
            } else {
                outputData.append(data)
            }
        }

        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                errorPipe.fileHandleForReading.readabilityHandler = nil
                errorLeave.leave()
            } else {
                errorData.append(data)
            }
        }

        // terminationHandler fires on a GCD thread when the process exits.
        process.terminationHandler = { _ in
            doneSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
            // Balance the groups we entered before run() was attempted.
            outputPipe.fileHandleForReading.readabilityHandler = nil
            errorPipe.fileHandleForReading.readabilityHandler = nil
            outputLeave.leave()
            errorLeave.leave()
            throw error
        }

        // Wait for termination or timeout.
        let result = doneSemaphore.wait(timeout: .now() + timeoutSeconds)

        if result == .timedOut || process.isRunning {
            // Tear down handlers before terminate so there is no race between
            // the readabilityHandler callbacks and readDataToEndOfFile below.
            outputPipe.fileHandleForReading.readabilityHandler = nil
            errorPipe.fileHandleForReading.readabilityHandler = nil
            if process.isRunning {
                process.terminate()
            }
            // The groups may still be pending if the handlers never fired EOF;
            // leave them so callers are not stuck.
            outputLeave.leave()
            errorLeave.leave()
            throw NSError(domain: "OsaScriptRunner", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "osascript timed out after \(timeoutSeconds)s"
            ])
        }

        // Process has exited normally.  Wait for the readability handlers to
        // drain fully, then read any remaining bytes not yet delivered.
        outputGroup.wait()
        errorGroup.wait()
        outputData.append(outputPipe.fileHandleForReading.readDataToEndOfFile())
        errorData.append(errorPipe.fileHandleForReading.readDataToEndOfFile())

        guard process.terminationStatus == 0 else {
            let message = String(data: errorData.value, encoding: .utf8) ?? "osascript failed"
            throw NSError(domain: "OsaScriptRunner", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: message.trimmingCharacters(in: .whitespacesAndNewlines)
            ])
        }

        return String(data: outputData.value, encoding: .utf8) ?? ""
    }
}

/// Leaves a DispatchGroup at most once, whatever thread calls it.
///
/// `Sendable` is *checked*, not `@unchecked`: the only mutable state (`didLeave`) lives inside an
/// `OSAllocatedUnfairLock`, and `DispatchGroup` is already `Sendable`. Concurrency is covered by
/// `AppleScriptContractTests` (100+ parallel `run` calls).
private final class OnceGroupLeave: Sendable {
    private let group: DispatchGroup
    private let didLeave = OSAllocatedUnfairLock(initialState: false)

    init(_ group: DispatchGroup) {
        self.group = group
    }

    func leave() {
        let isFirstLeave = didLeave.withLock { state -> Bool in
            guard !state else { return false }
            state = true
            return true
        }
        if isFirstLeave {
            group.leave()
        }
    }
}

// MARK: - Serial executor for NSAppleScript

/// Serialises all in-process AppleScript executions so at most one `NSAppleScript`
/// is live at a time (NSAppleScript is not thread-safe) and none runs on the main thread.
///
/// `Sendable` is *checked*: the only stored state is an immutable `DispatchQueue`, so the type carries
/// no `@unchecked` escape hatch. The queue serialises access; nothing else is shared.
final class AppleScriptSerialExecutor: Sendable {
    static let shared = AppleScriptSerialExecutor()
    private let queue: DispatchQueue

    init(label: String = "com.monitorz.applescript-serial") {
        queue = DispatchQueue(label: label, qos: .userInitiated)
    }

    /// Executes `work` on the serial queue and blocks the *calling* thread until it finishes.
    ///
    /// Submission never uses `queue.sync`: the work item is handed to the queue with `async` and the caller
    /// waits on its own semaphore, so the serial queue can never be entered re-entrantly and no async context
    /// is blocked on behalf of another task. Synchronous contexts only — async code uses `executeAsync`.
    func execute<T: Sendable>(_ work: @escaping @Sendable () throws -> T) throws -> T {
        // Written once on the queue and read after `finished.wait()`, which is the happens-before edge.
        nonisolated(unsafe) var outcome = Result<T, Error>.failure(CancellationError())
        let finished = DispatchSemaphore(value: 0)
        queue.async {
            outcome = Result { try work() }
            finished.signal()
        }
        finished.wait()
        return try outcome.get()
    }

    /// Async bridge over the same serial queue.
    ///
    /// - Serialisation: work items are submitted in call order to one FIFO queue that never blocks a
    ///   cooperative thread on the caller's side, so two `NSAppleScript` instances are never live at once.
    /// - Exactly-once resume: work completion, timeout and cancellation all funnel through
    ///   `PendingAppleScriptCall`, which resumes the continuation at most once.
    /// - Cancellation: cancelling the calling task resolves the call with `CancellationError`; queued work
    ///   that has not started yet is dropped instead of running a stale script.
    /// - Timeout: when `timeout` is provided the call throws after `timeout` seconds even if the script hangs.
    func executeAsync<T: Sendable>(
        timeout: TimeInterval? = nil,
        _ work: @escaping @Sendable () throws -> T
    ) async throws -> T {
        let call = PendingAppleScriptCall<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                call.attach(continuation)
                if let timeout, timeout > 0 {
                    call.startTimeout(after: timeout)
                }
                queue.async {
                    // Drop work that was cancelled or timed out while still queued.
                    guard call.shouldRun else { return }
                    call.resolve(Result { try work() })
                }
            }
        } onCancel: {
            call.cancel()
        }
    }
}

/// Bridge that resumes a continuation exactly once from whichever of
/// {work completion, timeout, cancellation} happens first.
///
/// `@unchecked Sendable` justification: the protected state is `continuation` (not `Sendable`), `isResolved`,
/// `isCancelled` and `timer`; every access to those fields happens while holding `lock` (an `NSLock`), and
/// `resolve`/`cancel` detach the continuation and timer inside the critical section so `resume` and
/// `timer.cancel()` run outside it (no lock re-entrancy). `CheckedContinuation` is not `Sendable`, which is
/// why a checked `Sendable` conformance is impossible here. Concurrently covered by the 100+ call TaskGroup
/// stress test in `AppleScriptContractTests`.
private final class PendingAppleScriptCall<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var isResolved = false
    private var isCancelled = false
    private var timer: DispatchSourceTimer?

    /// Attaches the continuation. A cancellation that arrived before the continuation existed is
    /// replayed here, so an early `cancel()` is never lost.
    func attach(_ continuation: CheckedContinuation<T, Error>) {
        lock.lock()
        guard !isResolved else {
            lock.unlock()
            // Cancellation is the only resolver that can win before the continuation is attached.
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    /// False when the request was cancelled or already resolved before the work item got to run.
    var shouldRun: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !isCancelled && !isResolved
    }

    func resolve(_ result: Result<T, Error>) {
        lock.lock()
        guard !isResolved else {
            lock.unlock()
            return
        }
        isResolved = true
        let continuation = continuation
        self.continuation = nil
        let timer = timer
        self.timer = nil
        lock.unlock()
        timer?.cancel()
        continuation?.resume(with: result)
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        lock.unlock()
        resolve(.failure(CancellationError()))
    }

    func startTimeout(after seconds: TimeInterval) {
        lock.lock()
        guard !isResolved, timer == nil else {
            lock.unlock()
            return
        }
        // The timer must live off the serial script queue: that queue is busy running the script.
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInitiated))
        self.timer = timer
        lock.unlock()

        timer.schedule(deadline: .now() + seconds)
        timer.setEventHandler { [weak self] in
            self?.resolve(.failure(NSError(domain: "AppleScriptSerialExecutor", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "AppleScript execution timed out after \(seconds)s"
            ])))
        }
        timer.resume()
    }
}

/// Fast, in-process AppleScript runner using NSAppleScript (avoids spawning `/usr/bin/osascript` processes).
/// Falls back to `OsaScriptRunner` if in-process execution encounters an error.
/// All NSAppleScript executions are serialised through a single DispatchQueue so they
/// never run concurrently and never run on the main thread.
struct InProcessAppleScriptRunner: AppleScriptRunning {
    private let fallbackRunner: OsaScriptRunner?
    /// Injectable executor – defaults to the process-wide serial executor; override in tests.
    private let executor: AppleScriptSerialExecutor

    init(fallbackToOsa: Bool = true, executor: AppleScriptSerialExecutor = .shared) {
        fallbackRunner = fallbackToOsa ? OsaScriptRunner() : nil
        self.executor = executor
    }

    func run(script: String) throws -> String {
        let fallbackRunner = fallbackRunner
        return try executor.execute {
            try Self.executeInProcess(script: script, fallbackRunner: fallbackRunner)
        }
    }

    func runAsync(script: String, timeout: TimeInterval? = nil) async throws -> String {
        let fallbackRunner = fallbackRunner
        return try await executor.executeAsync(timeout: timeout) {
            try Self.executeInProcess(script: script, fallbackRunner: fallbackRunner)
        }
    }

    /// Runs the script through `NSAppleScript`, falling back to `/usr/bin/osascript` on failure.
    /// Must only be called from `AppleScriptSerialExecutor` (NSAppleScript is not thread-safe).
    private static func executeInProcess(script: String, fallbackRunner: OsaScriptRunner?) throws -> String {
        var errorInfo: NSDictionary?
        if let appleScript = NSAppleScript(source: script) {
            let result = appleScript.executeAndReturnError(&errorInfo)
            if errorInfo == nil {
                return result.stringValue ?? ""
            }
        }

        if let fallbackRunner {
            return try fallbackRunner.run(script: script)
        }

        let message = errorInfo?[NSAppleScript.errorMessage] as? String ?? "AppleScript execution failed"
        let errorNumber = (errorInfo?[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? -1
        throw NSError(domain: "InProcessAppleScriptRunner", code: errorNumber, userInfo: [
            NSLocalizedDescriptionKey: message
        ])
    }
}

/// Buffer for pipe output written by `readabilityHandler` (background queue) and read by the caller.
///
/// `Sendable` is *checked*: the accumulated `Data` is the only mutable state and it lives inside an
/// `OSAllocatedUnfairLock`. Concurrently covered by the 100+ parallel `OsaScriptRunner.run` test in
/// `AppleScriptContractTests`.
private final class LockedData: Sendable {
    private let storage = OSAllocatedUnfairLock(initialState: Data())

    var value: Data {
        storage.withLock { $0 }
    }

    func append(_ chunk: Data) {
        storage.withLock { $0.append(chunk) }
    }
}
