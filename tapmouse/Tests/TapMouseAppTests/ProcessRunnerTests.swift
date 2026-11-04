import Foundation
import TapMouseCore
import XCTest

final class ProcessRunnerTests: XCTestCase {
    func testTimeoutKillsChildProcess() {
        let runner = SystemProcessRunner()
        let start = Date()
        let result = runner.run(
            executable: "/bin/sleep",
            arguments: ["5"],
            timeout: 1.0
        )
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertTrue(result.timedOut, "Process should be timed out")
        XCTAssertTrue(
            elapsed >= 0.8 && elapsed < 3.0,
            "Child should be killed within ~1s, took \(elapsed)s"
        )
    }

    func testLargeOutputDoesNotDeadlock() {
        let runner = SystemProcessRunner()
        // Generate ~200 KB of stdout
        let result = runner.run(
            executable: "/usr/bin/python3",
            arguments: ["-c", "import sys; sys.stdout.write('x' * 204800)"],
            timeout: 5.0
        )

        XCTAssertFalse(result.timedOut, "Process should not time out")
        XCTAssertEqual(result.status, 0, "Exit code should be 0")
        XCTAssertEqual(result.stdout.count, 204_800, "Should read all 200 KB without deadlocking")
    }

    func testSuccessfulCommandReturnsOutput() {
        let runner = SystemProcessRunner()
        let result = runner.run(
            executable: "/bin/echo",
            arguments: ["hello world"],
            timeout: 2.0
        )

        XCTAssertEqual(result.status, 0)
        XCTAssertFalse(result.timedOut)
        XCTAssertEqual(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "hello world")
    }

    func testProcessTrappingSIGTERMIsKilledBySIGKILL() {
        let runner = SystemProcessRunner()
        let start = Date()
        let result = runner.run(
            executable: "/bin/sh",
            arguments: ["-c", "trap '' TERM; sleep 30"],
            timeout: 0.5
        )
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertTrue(result.timedOut, "Process should be timed out")
        XCTAssertTrue(
            elapsed < 2.5,
            "Process trapping TERM should be terminated with SIGKILL within ~2s, took \(elapsed)s"
        )
    }
}
