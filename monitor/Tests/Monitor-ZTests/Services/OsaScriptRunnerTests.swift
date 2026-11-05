import Foundation
import Testing

/// Tests for OsaScriptRunner (B4): injectable executable/timeout, balanced groups,
/// semaphore-based wait, timeout -> child gone, non-zero exit -> error, missing exe -> throws.
@Suite("OsaScriptRunner Tests")
struct OsaScriptRunnerTests {
    // MARK: - Success

    @Test("Returns stdout for successful script")
    func successOutput() throws {
        let runner = OsaScriptRunner(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            extraArguments: ["-c"],
            timeoutSeconds: 5
        )
        let output = try runner.run(script: "echo hello")
        #expect(output.trimmingCharacters(in: .whitespacesAndNewlines) == "hello")
    }

    @Test("Returns empty string for no output")
    func emptyOutput() throws {
        let runner = OsaScriptRunner(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            extraArguments: ["-c"],
            timeoutSeconds: 5
        )
        let output = try runner.run(script: "true")
        #expect(output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    // MARK: - Non-zero exit

    @Test("Non-zero exit status throws error containing stderr")
    func nonZeroExitThrows() throws {
        let runner = OsaScriptRunner(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            extraArguments: ["-c"],
            timeoutSeconds: 5
        )
        var caught: Error?
        do {
            _ = try runner.run(script: "echo 'bad output' >&2; exit 1")
        } catch {
            caught = error
        }
        #expect(caught != nil)
        let nsErr = caught as? NSError
        #expect(nsErr?.domain == "OsaScriptRunner")
        #expect(nsErr?.code == 1)
        let desc = nsErr?.localizedDescription ?? ""
        #expect(desc.contains("bad output"))
    }

    // MARK: - Timeout

    @Test("Timeout terminates child process and throws", .timeLimit(.minutes(1)))
    func timeoutKillsChild() async throws {
        let uniqueDuration = "10.\(Int.random(in: 100_000 ... 999_999))"
        let runner = OsaScriptRunner(
            executableURL: URL(fileURLWithPath: "/bin/sleep"),
            extraArguments: [],
            timeoutSeconds: 0.3
        )
        var caught: Error?
        do {
            _ = try runner.run(script: uniqueDuration)
        } catch {
            caught = error
        }
        #expect(caught != nil)
        let nsErr = caught as? NSError
        #expect(nsErr?.code == -1)
        #expect(nsErr?.domain == "OsaScriptRunner")
        let desc = nsErr?.localizedDescription ?? ""
        #expect(desc.contains("timed out"))

        // After throwing, the child process (/bin/sleep <uniqueDuration>) must have been terminated;
        // verify by confirming no process with that unique argument lingers.
        let isGone = await TestHelpers.eventually(timeout: 2.0) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/sh")
            proc.arguments = ["-c", "ps -eo args | grep -v grep | grep 'sleep \(uniqueDuration)'"]
            let pipe = Pipe()
            proc.standardOutput = pipe
            try? proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus != 0
        }
        #expect(isGone, "The child process /bin/sleep must be terminated and gone")
    }

    // MARK: - Missing executable

    @Test("Missing executable throws and does not leak")
    func missingExecutableThrows() {
        let runner = OsaScriptRunner(
            executableURL: URL(fileURLWithPath: "/nonexistent/binary"),
            extraArguments: [],
            timeoutSeconds: 5
        )
        var caught: Error?
        do {
            _ = try runner.run(script: "anything")
        } catch {
            caught = error
        }
        #expect(caught != nil)
    }

    // MARK: - Multi-line output

    @Test("Multi-line stdout is fully captured")
    func multiLineOutput() throws {
        let runner = OsaScriptRunner(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            extraArguments: ["-c"],
            timeoutSeconds: 5
        )
        let output = try runner.run(script: "printf 'line1\\nline2\\nline3\\n'")
        #expect(output.contains("line1"))
        #expect(output.contains("line2"))
        #expect(output.contains("line3"))
    }

    // MARK: - Non-zero exit with empty stderr

    @Test("Non-zero exit with no stderr falls back to exit code")
    func nonZeroNoStderr() {
        let runner = OsaScriptRunner(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            extraArguments: ["-c"],
            timeoutSeconds: 5
        )
        var caught: Error?
        do {
            _ = try runner.run(script: "exit 42")
        } catch {
            caught = error
        }
        let nsErr = caught as? NSError
        #expect(nsErr?.code == 42)
    }
}
