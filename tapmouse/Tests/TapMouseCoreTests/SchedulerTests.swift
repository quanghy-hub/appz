import TapMouseCore
import XCTest

final class SchedulerTests: XCTestCase {
    func testManualSchedulerRunsOnlyDueTasksInOrderAndTracksPendingCount() {
        let scheduler = ManualScheduler()
        var executionLog: [String] = []

        XCTAssertEqual(scheduler.pendingCount, 0)

        scheduler.schedule(after: 10.0) {
            executionLog.append("task-10")
        }
        scheduler.schedule(after: 5.0) {
            executionLog.append("task-5")
        }
        scheduler.schedule(after: 15.0) {
            executionLog.append("task-15")
        }

        XCTAssertEqual(scheduler.pendingCount, 3)

        scheduler.advance(by: 4.0)
        XCTAssertTrue(executionLog.isEmpty)
        XCTAssertEqual(scheduler.pendingCount, 3)

        scheduler.advance(by: 2.0) // Now at t = 6.0
        XCTAssertEqual(executionLog, ["task-5"])
        XCTAssertEqual(scheduler.pendingCount, 2)

        scheduler.advance(by: 5.0) // Now at t = 11.0
        XCTAssertEqual(executionLog, ["task-5", "task-10"])
        XCTAssertEqual(scheduler.pendingCount, 1)

        scheduler.advance(by: 5.0) // Now at t = 16.0
        XCTAssertEqual(executionLog, ["task-5", "task-10", "task-15"])
        XCTAssertEqual(scheduler.pendingCount, 0)
    }

    func testManualSchedulerCancelPreventsRun() {
        let scheduler = ManualScheduler()
        var executed = false

        let task = scheduler.schedule(after: 5.0) {
            executed = true
        }

        XCTAssertEqual(scheduler.pendingCount, 1)
        task.cancel()
        XCTAssertEqual(scheduler.pendingCount, 0)

        scheduler.advance(by: 10.0)
        XCTAssertFalse(executed)
        XCTAssertEqual(scheduler.pendingCount, 0)
    }

    func testManualSchedulerTaskScheduledDuringAdvanceRunsInSameAdvanceIfDue() {
        let scheduler = ManualScheduler()
        var executionLog: [String] = []

        scheduler.schedule(after: 2.0) {
            executionLog.append("task-1")
            // Schedule task-2 with 1s delay (due at 2.0 + 1.0 = 3.0)
            scheduler.schedule(after: 1.0) {
                executionLog.append("task-2")
            }
        }

        // Advance by 5.0: both task-1 (due at 2.0) and task-2 (due at 3.0) should run
        scheduler.advance(by: 5.0)
        XCTAssertEqual(executionLog, ["task-1", "task-2"])
        XCTAssertEqual(scheduler.pendingCount, 0)
    }

    func testManualSchedulerEqualDueTimesKeepSchedulingOrder() {
        let scheduler = ManualScheduler()
        var executionLog: [Int] = []

        for index in 0 ..< 10 {
            scheduler.schedule(after: 1.0) {
                executionLog.append(index)
            }
        }

        scheduler.advance(by: 1.0)
        XCTAssertEqual(executionLog, Array(0 ..< 10))
    }

    func testMainQueueSchedulerRunsTask() {
        let expectation = expectation(description: "MainQueueScheduler task executes")
        var executed = false

        MainQueueScheduler.shared.schedule(after: 0.01) {
            executed = true
            expectation.fulfill()
        }

        wait(for: [expectation], timeout: 1.0)
        XCTAssertTrue(executed)
    }

    func testMainQueueSchedulerCancelledTaskDoesNotRun() {
        let expectation = expectation(description: "Cancelled task should not execute")
        expectation.isInverted = true

        let task = MainQueueScheduler.shared.schedule(after: 0.02) {
            expectation.fulfill()
        }
        task.cancel()

        wait(for: [expectation], timeout: 0.05)
    }
}
