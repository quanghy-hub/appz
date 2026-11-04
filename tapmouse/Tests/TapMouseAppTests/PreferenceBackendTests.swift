import CoreFoundation
import Foundation
import TapMouseCore
import XCTest

private final class MockProcessRunner: ProcessRunning, @unchecked Sendable {
    var recordedCalls: [(executable: String, arguments: [String], timeout: TimeInterval)] = []
    var stubbedResult: ProcessResult

    init(stubbedResult: ProcessResult = ProcessResult(status: 0, stdout: "", stderr: "", timedOut: false)) {
        self.stubbedResult = stubbedResult
    }

    func run(executable: String, arguments: [String], timeout: TimeInterval) -> ProcessResult {
        recordedCalls.append((executable, arguments, timeout))
        return stubbedResult
    }
}

private final class MockPreferenceBackend: PreferenceBackend, @unchecked Sendable {
    var writeCallCount = 0
    var deleteCallCount = 0
    var lastWriteArgs: (domain: String, key: String, value: String, valueType: PreferenceValueType, currentHost: Bool)?
    var lastDeleteArgs: (domain: String, key: String, currentHost: Bool)?
    var writeReturn = true
    var deleteReturn = true

    func read(domain _: String, key _: String, currentHost _: Bool) -> String? {
        nil
    }

    func write(domain: String, key: String, value: String, valueType: PreferenceValueType, currentHost: Bool) -> Bool {
        writeCallCount += 1
        lastWriteArgs = (domain, key, value, valueType, currentHost)
        return writeReturn
    }

    func delete(domain: String, key: String, currentHost: Bool) -> Bool {
        deleteCallCount += 1
        lastDeleteArgs = (domain, key, currentHost)
        return deleteReturn
    }
}

final class PreferenceBackendTests: XCTestCase {
    // MARK: - PreferenceValueType

    func testPreferenceValueTypeDefaultsFlags() {
        XCTAssertEqual(PreferenceValueType.int.defaultsFlag, "-int")
        XCTAssertEqual(PreferenceValueType.bool.defaultsFlag, "-bool")
    }

    // MARK: - DefaultsCLIBackend

    func testDefaultsCLIBackendReadNormal() {
        let runner = MockProcessRunner(
            stubbedResult: ProcessResult(status: 0, stdout: "  42 \n", stderr: "", timedOut: false)
        )
        let backend = DefaultsCLIBackend(runner: runner)

        let result = backend.read(domain: "com.example.app", key: "MyKey", currentHost: false)
        XCTAssertEqual(result, "42")
        XCTAssertEqual(runner.recordedCalls.count, 1)
        XCTAssertEqual(runner.recordedCalls[0].executable, "/usr/bin/defaults")
        XCTAssertEqual(runner.recordedCalls[0].arguments, ["read", "com.example.app", "MyKey"])
        XCTAssertEqual(runner.recordedCalls[0].timeout, 3.0)
    }

    func testDefaultsCLIBackendReadCurrentHost() {
        let runner = MockProcessRunner(
            stubbedResult: ProcessResult(status: 0, stdout: "true\n", stderr: "", timedOut: false)
        )
        let backend = DefaultsCLIBackend(runner: runner)

        let result = backend.read(domain: "com.example.app", key: "MyKey", currentHost: true)
        XCTAssertEqual(result, "true")
        XCTAssertEqual(runner.recordedCalls.count, 1)
        XCTAssertEqual(runner.recordedCalls[0].arguments, ["-currentHost", "read", "com.example.app", "MyKey"])
    }

    func testDefaultsCLIBackendReadFailureOrEmpty() {
        let failureRunner = MockProcessRunner(
            stubbedResult: ProcessResult(status: 1, stdout: "", stderr: "does not exist", timedOut: false)
        )
        let failureBackend = DefaultsCLIBackend(runner: failureRunner)
        XCTAssertNil(failureBackend.read(domain: "com.example.app", key: "MyKey", currentHost: false))

        let emptyRunner = MockProcessRunner(
            stubbedResult: ProcessResult(status: 0, stdout: "   \n", stderr: "", timedOut: false)
        )
        let emptyBackend = DefaultsCLIBackend(runner: emptyRunner)
        XCTAssertNil(emptyBackend.read(domain: "com.example.app", key: "MyKey", currentHost: false))
    }

    func testDefaultsCLIBackendWrite() {
        let runner = MockProcessRunner(
            stubbedResult: ProcessResult(status: 0, stdout: "", stderr: "", timedOut: false)
        )
        let backend = DefaultsCLIBackend(runner: runner)

        let success = backend.write(
            domain: "com.example.app",
            key: "Count",
            value: "10",
            valueType: .int,
            currentHost: false
        )
        XCTAssertTrue(success)
        XCTAssertEqual(runner.recordedCalls[0].arguments, ["write", "com.example.app", "Count", "-int", "10"])

        let hostSuccess = backend.write(
            domain: "com.example.app",
            key: "Enabled",
            value: "1",
            valueType: .bool,
            currentHost: true
        )
        XCTAssertTrue(hostSuccess)
        XCTAssertEqual(
            runner.recordedCalls[1].arguments,
            ["-currentHost", "write", "com.example.app", "Enabled", "-bool", "1"]
        )
    }

    func testDefaultsCLIBackendDelete() {
        let runner = MockProcessRunner(
            stubbedResult: ProcessResult(status: 0, stdout: "", stderr: "", timedOut: false)
        )
        let backend = DefaultsCLIBackend(runner: runner)

        let success = backend.delete(domain: "com.example.app", key: "Count", currentHost: false)
        XCTAssertTrue(success)
        XCTAssertEqual(runner.recordedCalls[0].arguments, ["delete", "com.example.app", "Count"])

        let hostSuccess = backend.delete(domain: "com.example.app", key: "Count", currentHost: true)
        XCTAssertTrue(hostSuccess)
        XCTAssertEqual(runner.recordedCalls[1].arguments, ["-currentHost", "delete", "com.example.app", "Count"])
    }

    func testPreferenceBackendExtensionMethods() {
        let runner = MockProcessRunner(
            stubbedResult: ProcessResult(status: 0, stdout: "ok", stderr: "", timedOut: false)
        )
        let backend: PreferenceBackend = DefaultsCLIBackend(runner: runner)

        _ = backend.read(domain: "dom", key: "k")
        XCTAssertEqual(runner.recordedCalls[0].arguments, ["read", "dom", "k"])

        _ = backend.write(domain: "dom", key: "k", value: "v", valueType: .int)
        XCTAssertEqual(runner.recordedCalls[1].arguments, ["write", "dom", "k", "-int", "v"])

        _ = backend.delete(domain: "dom", key: "k")
        XCTAssertEqual(runner.recordedCalls[2].arguments, ["delete", "dom", "k"])
    }

    // MARK: - CFPreferencesBackend with Real Throwaway Domain

    func testCFPreferencesBackendThrowawayDomainRoundTrip() {
        let domain = "com.tapmouse.tests.\(UUID().uuidString)"
        let backend = CFPreferencesBackend(fallbackBackend: nil)

        defer {
            _ = backend.delete(domain: domain, key: "testInt", currentHost: false)
            _ = backend.delete(domain: domain, key: "testBoolTrue", currentHost: false)
            _ = backend.delete(domain: domain, key: "testBoolFalse", currentHost: false)
        }

        // Initially absent
        XCTAssertNil(backend.read(domain: domain, key: "testInt", currentHost: false))

        // Write int
        let intWritten = backend.write(
            domain: domain,
            key: "testInt",
            value: "123",
            valueType: .int,
            currentHost: false
        )
        XCTAssertTrue(intWritten)
        XCTAssertEqual(backend.read(domain: domain, key: "testInt", currentHost: false), "123")

        // Write bool true
        let boolTrueWritten = backend.write(
            domain: domain,
            key: "testBoolTrue",
            value: "1",
            valueType: .bool,
            currentHost: false
        )
        XCTAssertTrue(boolTrueWritten)
        XCTAssertEqual(backend.read(domain: domain, key: "testBoolTrue", currentHost: false), "1")

        // Write bool false ("false", "no", "0")
        let boolFalseWritten = backend.write(
            domain: domain,
            key: "testBoolFalse",
            value: "false",
            valueType: .bool,
            currentHost: false
        )
        XCTAssertTrue(boolFalseWritten)
        XCTAssertEqual(backend.read(domain: domain, key: "testBoolFalse", currentHost: false), "0")

        // Delete keys
        let intDeleted = backend.delete(domain: domain, key: "testInt", currentHost: false)
        XCTAssertTrue(intDeleted)
        XCTAssertNil(backend.read(domain: domain, key: "testInt", currentHost: false))

        let boolDeleted = backend.delete(domain: domain, key: "testBoolTrue", currentHost: false)
        XCTAssertTrue(boolDeleted)
        XCTAssertNil(backend.read(domain: domain, key: "testBoolTrue", currentHost: false))
    }

    func testCFPreferencesBackendGlobalDomainMapping() {
        let backend = CFPreferencesBackend(fallbackBackend: nil)
        // Reading a non-existent key in NSGlobalDomain returns nil cleanly
        let result1 = backend.read(domain: "NSGlobalDomain", key: "NonExistentKey_\(UUID().uuidString)")
        XCTAssertNil(result1)

        let result2 = backend.read(domain: ".GlobalPreferences", key: "NonExistentKey_\(UUID().uuidString)")
        XCTAssertNil(result2)
    }

    func testCFPreferencesBackendFallbackOnInvalidIntOrFailure() {
        let mockFallback = MockPreferenceBackend()
        let backend = CFPreferencesBackend(fallbackBackend: mockFallback)

        // Invalid int: "abc" cannot be parsed as Int
        let written = backend.write(
            domain: "com.tapmouse.tests.fake",
            key: "invalidKey",
            value: "abc",
            valueType: .int,
            currentHost: false
        )
        // Invalid int cannot create CFPropertyList, returns false before fallback
        XCTAssertFalse(written)
        XCTAssertEqual(mockFallback.writeCallCount, 0)
    }

    // MARK: - ProcessRunner Edge Cases

    func testProcessRunnerNonZeroExit() {
        let runner = SystemProcessRunner()
        let result = runner.run(
            executable: "/bin/sh",
            arguments: ["-c", "exit 42"],
            timeout: 2.0
        )
        XCTAssertEqual(result.status, 42)
        XCTAssertEqual(result.exitCode, 42)
        XCTAssertFalse(result.timedOut)
    }

    func testProcessRunnerMissingExecutable() {
        let runner = SystemProcessRunner()
        let result = runner.run(
            executable: "/nonexistent/binary/\(UUID().uuidString)",
            arguments: [],
            timeout: 2.0
        )
        XCTAssertEqual(result.status, -1)
        XCTAssertEqual(result.exitCode, -1)
        XCTAssertFalse(result.timedOut)
        XCTAssertFalse(result.stderr.isEmpty)
    }

    func testProcessRunnerStderrCapture() {
        let runner = SystemProcessRunner()
        let result = runner.run(
            executable: "/bin/sh",
            arguments: ["-c", "echo hello_stderr >&2; exit 2"],
            timeout: 2.0
        )
        XCTAssertEqual(result.status, 2)
        XCTAssertTrue(result.stderr.contains("hello_stderr"))
    }

    func testProcessRunnerDefaultTimeout() {
        let runner = SystemProcessRunner()
        let result = runner.run(
            executable: "/bin/echo",
            arguments: ["default-timeout-check"]
        )
        XCTAssertEqual(result.status, 0)
        XCTAssertTrue(result.stdout.contains("default-timeout-check"))
    }
}
