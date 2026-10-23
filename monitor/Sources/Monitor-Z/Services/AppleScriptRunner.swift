import Foundation

protocol AppleScriptRunning: Sendable {
    func run(script: String) throws -> String
}

struct OsaScriptRunner: AppleScriptRunning {
    /// Timeout for osascript execution to prevent indefinite blocking on hung scripts.
    private let timeoutSeconds: TimeInterval = 8.0

    func run(script: String) throws -> String {
        let process = Process()
        let output = Pipe()
        let error = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = output
        process.standardError = error

        // Use asynchronous reading to avoid pipe buffer deadlock (64KB limit)
        let outputData = LockedData()
        let errorData = LockedData()
        let outputGroup = DispatchGroup()
        let errorGroup = DispatchGroup()

        outputGroup.enter()
        errorGroup.enter()

        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                output.fileHandleForReading.readabilityHandler = nil
                outputGroup.leave()
            } else {
                outputData.append(data)
            }
        }

        error.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                error.fileHandleForReading.readabilityHandler = nil
                errorGroup.leave()
            } else {
                errorData.append(data)
            }
        }

        try process.run()

        // Wait with timeout
        let timeoutDate = Date().addingTimeInterval(timeoutSeconds)
        while process.isRunning, Date() < timeoutDate {
            Thread.sleep(forTimeInterval: 0.05)
        }

        if process.isRunning {
            process.terminate()
            output.fileHandleForReading.readabilityHandler = nil
            error.fileHandleForReading.readabilityHandler = nil
            throw NSError(domain: "OsaScriptRunner", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "osascript timed out after \(timeoutSeconds)s"
            ])
        }

        // Drain remaining data
        output.fileHandleForReading.readabilityHandler = nil
        error.fileHandleForReading.readabilityHandler = nil
        outputData.append(output.fileHandleForReading.readDataToEndOfFile())
        errorData.append(error.fileHandleForReading.readDataToEndOfFile())

        guard process.terminationStatus == 0 else {
            let message = String(data: errorData.value, encoding: .utf8) ?? "osascript failed"
            throw NSError(domain: "OsaScriptRunner", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: message.trimmingCharacters(in: .whitespacesAndNewlines)
            ])
        }

        return String(data: outputData.value, encoding: .utf8) ?? ""
    }
}

/// Fast, in-process AppleScript runner using NSAppleScript (avoids spawning `/usr/bin/osascript` processes).
/// Falls back to `OsaScriptRunner` if in-process execution encounters an error.
struct InProcessAppleScriptRunner: AppleScriptRunning {
    private let fallbackRunner: OsaScriptRunner?

    init(fallbackToOsa: Bool = true) {
        fallbackRunner = fallbackToOsa ? OsaScriptRunner() : nil
    }

    func run(script: String) throws -> String {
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
