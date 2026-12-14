import Darwin
import Foundation

public struct ProcessResult: Sendable, Equatable {
    public var status: Int32
    public var stdout: String
    public var stderr: String
    public var timedOut: Bool

    public var exitCode: Int32 {
        status
    }

    public init(status: Int32, stdout: String, stderr: String, timedOut: Bool) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }
}

public protocol ProcessRunning: Sendable {
    func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval
    ) -> ProcessResult
}

public extension ProcessRunning {
    func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval = 3.0
    ) -> ProcessResult {
        run(executable: executable, arguments: arguments, timeout: timeout)
    }

    /// Async overload: runs the blocking sync implementation off the caller executor.
    /// The sync API above is unchanged for existing callers.
    func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval = 3.0
    ) async -> ProcessResult {
        await Task.detached(priority: .utility) {
            run(executable: executable, arguments: arguments, timeout: timeout)
        }.value
    }
}

private final class PipeReader: @unchecked Sendable {
    private let handle: FileHandle
    private(set) var data = Data()

    init(handle: FileHandle) {
        self.handle = handle
    }

    func read() {
        data = handle.readDataToEndOfFile()
    }
}

public final class SystemProcessRunner: ProcessRunning, @unchecked Sendable {
    public static let shared = SystemProcessRunner()

    public init() {}

    public func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval
    ) -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        let stdoutReader = PipeReader(handle: outputPipe.fileHandleForReading)
        let stderrReader = PipeReader(handle: errorPipe.fileHandleForReading)

        let readGroup = DispatchGroup()
        let queue = DispatchQueue(label: "com.appz.process-runner.read", attributes: .concurrent)

        readGroup.enter()
        queue.async {
            stdoutReader.read()
            readGroup.leave()
        }

        readGroup.enter()
        queue.async {
            stderrReader.read()
            readGroup.leave()
        }

        let exitSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            exitSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
            try? outputPipe.fileHandleForWriting.close()
            try? errorPipe.fileHandleForWriting.close()
            readGroup.wait()
            return ProcessResult(
                status: -1,
                stdout: "",
                stderr: error.localizedDescription,
                timedOut: false
            )
        }

        try? outputPipe.fileHandleForWriting.close()
        try? errorPipe.fileHandleForWriting.close()

        var timedOut = false
        if exitSemaphore.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            terminateProcess(process, exitSemaphore: exitSemaphore)
        }

        process.waitUntilExit()
        if timedOut {
            if readGroup.wait(timeout: .now() + 0.5) == .timedOut {
                try? outputPipe.fileHandleForReading.close()
                try? errorPipe.fileHandleForReading.close()
                readGroup.wait()
            }
        } else {
            readGroup.wait()
        }

        let stdoutString = String(data: stdoutReader.data, encoding: .utf8) ?? ""
        let stderrString = String(data: stderrReader.data, encoding: .utf8) ?? ""

        return ProcessResult(
            status: process.terminationStatus,
            stdout: stdoutString,
            stderr: stderrString,
            timedOut: timedOut
        )
    }

    private func terminateProcess(_ process: Process, exitSemaphore: DispatchSemaphore) {
        process.terminate()
        if exitSemaphore.wait(timeout: .now() + 0.5) == .timedOut {
            let pid = process.processIdentifier
            if pid > 0 {
                kill(pid, SIGKILL)
            }
            _ = exitSemaphore.wait(timeout: .now() + 0.5)
        }
    }
}
