import Foundation

protocol AppleScriptRunning: Sendable {
    func run(script: String) throws -> String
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
private final class OnceGroupLeave: @unchecked Sendable {
    private let group: DispatchGroup
    private let lock = NSLock()
    private var didLeave = false

    init(_ group: DispatchGroup) {
        self.group = group
    }

    func leave() {
        lock.lock()
        defer { lock.unlock() }
        guard !didLeave else { return }
        didLeave = true
        group.leave()
    }
}

// MARK: - Serial executor for NSAppleScript

/// Serialises all in-process AppleScript executions so at most one `NSAppleScript`
/// is live at a time (NSAppleScript is not thread-safe) and none runs on the main thread.
final class AppleScriptSerialExecutor: @unchecked Sendable {
    static let shared = AppleScriptSerialExecutor()
    private let queue = DispatchQueue(label: "com.monitorz.applescript-serial", qos: .userInitiated)

    /// Executes `work` on the serial queue and returns its result.
    func execute<T: Sendable>(_ work: @Sendable () throws -> T) throws -> T {
        var result: Result<T, Error>?
        queue.sync {
            result = Result { try work() }
        }
        return try result!.get()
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
        try executor.execute {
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
}

/// Buffer for pipe output written by `readabilityHandler` (background queue) and read by the caller.
private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    var value: Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }
}
