import Foundation
@testable import TranslatZ
import XCTest

@MainActor
final class TranslationPanelHelpersTests: XCTestCase {
    func testRequestGuardInitialStateAndIncrement() {
        let guardTracker = TranslationRequestGuard()
        XCTAssertEqual(guardTracker.currentRequestID, 0)

        let first = guardTracker.nextRequestID()
        XCTAssertEqual(first, 1)
        XCTAssertEqual(guardTracker.currentRequestID, 1)

        XCTAssertTrue(guardTracker.isValid(requestID: 1))
        XCTAssertFalse(guardTracker.isValid(requestID: 0))
        XCTAssertFalse(guardTracker.isValid(requestID: 1, isCancelled: true))
    }

    func testRequestGuardInvalidation() {
        let guardTracker = TranslationRequestGuard()
        let id = guardTracker.nextRequestID()
        XCTAssertTrue(guardTracker.isValid(requestID: id))

        guardTracker.invalidate()
        XCTAssertFalse(guardTracker.isValid(requestID: id), "Invalidated request ID must be rejected")
    }

    func testCopiedStateHelperMarkCopiedAndAutoReset() async {
        let tracker = TranslationPanelCopiedState()
        XCTAssertFalse(tracker.isCopied)

        var stateChanges: [Bool] = []
        let expectation = expectation(description: "Reset to false")

        tracker.markCopied(
            delay: 0.05,
            onStateChange: { state in
                stateChanges.append(state)
                if !state {
                    expectation.fulfill()
                }
            },
            customSleep: { _ in }
        )

        XCTAssertTrue(tracker.isCopied)
        await fulfillment(of: [expectation], timeout: 1.0)
        XCTAssertFalse(tracker.isCopied)
        XCTAssertEqual(stateChanges, [true, false])
    }

    func testCopiedStateHelperCancellation() {
        let tracker = TranslationPanelCopiedState()
        tracker.markCopied(
            delay: 10.0,
            customSleep: { _ in
                try await Task.sleep(nanoseconds: 1_000_000_000)
            }
        )

        XCTAssertTrue(tracker.isCopied)
        tracker.cancel()
        XCTAssertTrue(tracker.isCopied)
        tracker.reset()
        XCTAssertFalse(tracker.isCopied)
    }
}
