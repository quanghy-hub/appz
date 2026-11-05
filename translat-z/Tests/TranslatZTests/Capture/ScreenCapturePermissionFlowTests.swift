import Foundation
import XCTest

/// Additional flow tests for ScreenCapturePermission covering paths not in existing tests:
/// - checkAccess records alreadyRequested on first call
/// - checkAccess with preflight true (never calls request)
/// - checkAccess when alreadyRequested + requestResult true -> .proceed
/// - requestAccessIfNeeded returns true when proceed, false otherwise
/// - isGranted delegates to CGPreflightScreenCaptureAccess (smoke test only)
/// - decide() pure logic (supplementing existing table tests)
final class ScreenCapturePermissionFlowTests: XCTestCase {
    // MARK: - checkAccess stores alreadyRequested on first call

    func testCheckAccessSetsAlreadyRequestedAfterFirstCall() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertFalse(defaults.bool(forKey: "ScreenCapturePermissionAlreadyRequested"))

        _ = ScreenCapturePermission.checkAccess(
            userDefaults: defaults,
            preflight: { false },
            request: { false }
        )

        XCTAssertTrue(
            defaults.bool(forKey: "ScreenCapturePermissionAlreadyRequested"),
            "alreadyRequested flag should be set after first checkAccess call"
        )
    }

    func testCheckAccessDoesNotOverwriteAlreadyRequestedOnSubsequentCalls() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // First call
        _ = ScreenCapturePermission.checkAccess(
            userDefaults: defaults,
            preflight: { false },
            request: { false }
        )
        // Second call – flag must still be true
        _ = ScreenCapturePermission.checkAccess(
            userDefaults: defaults,
            preflight: { false },
            request: { false }
        )
        XCTAssertTrue(defaults.bool(forKey: "ScreenCapturePermissionAlreadyRequested"))
    }

    // MARK: - preflight true -> proceed (request never called)

    func testCheckAccessPreflightTrueReturnsProceedWithoutCallingRequest() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var requestCalled = false
        let decision = ScreenCapturePermission.checkAccess(
            userDefaults: defaults,
            preflight: { true },
            request: { requestCalled = true; return true }
        )

        XCTAssertEqual(decision, .proceed)
        XCTAssertFalse(requestCalled, "request should not be called when preflight passes")
    }

    // MARK: - alreadyRequested + request true -> .proceed

    func testCheckAccessAlreadyRequestedAndGrantedReturnsProceed() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Simulate already requested
        defaults.set(true, forKey: "ScreenCapturePermissionAlreadyRequested")

        let decision = ScreenCapturePermission.checkAccess(
            userDefaults: defaults,
            preflight: { false },
            request: { true } // Now user has granted
        )

        XCTAssertEqual(decision, .proceed)
    }

    // MARK: - first request + granted immediately -> .proceed

    func testCheckAccessFirstRequestAndGrantedReturnsProceed() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let decision = ScreenCapturePermission.checkAccess(
            userDefaults: defaults,
            preflight: { false },
            request: { true }
        )

        XCTAssertEqual(decision, .proceed)
    }

    // MARK: - requestAccessIfNeeded

    func testRequestAccessIfNeededContractTrueViaProceedDecision() {
        // Verify the contract: decide() returning .proceed means requestAccessIfNeeded returns true
        let decision = ScreenCapturePermission.decide(
            preflightGranted: true,
            alreadyRequestedBefore: true,
            requestResult: false
        )
        XCTAssertEqual(decision, .proceed)
    }

    func testRequestAccessIfNeededContractFalseViaDeniedDecision() {
        let decision = ScreenCapturePermission.decide(
            preflightGranted: false,
            alreadyRequestedBefore: true,
            requestResult: false
        )
        XCTAssertEqual(decision, .denied)
    }

    // MARK: - decide() edge cases

    func testDecidePreflightTrueIgnoresRequestResult() {
        // When preflight granted, requestResult is an autoclosure – it must NOT be evaluated
        // (we can't observe it here, but we verify the outcome for all combinations)
        for reqResult in [true, false] {
            let d = ScreenCapturePermission.decide(
                preflightGranted: true,
                alreadyRequestedBefore: false,
                requestResult: reqResult
            )
            XCTAssertEqual(d, .proceed)
        }
    }

    func testDecideNotRequestedGrantedReturnsProceed() {
        let d = ScreenCapturePermission.decide(
            preflightGranted: false,
            alreadyRequestedBefore: false,
            requestResult: true
        )
        XCTAssertEqual(d, .proceed)
    }

    func testDecideNotRequestedDeniedReturnsPromptShown() {
        let d = ScreenCapturePermission.decide(
            preflightGranted: false,
            alreadyRequestedBefore: false,
            requestResult: false
        )
        XCTAssertEqual(d, .promptShownWaitForUser)
    }

    func testDecideAlreadyRequestedGrantedReturnsProceed() {
        let d = ScreenCapturePermission.decide(
            preflightGranted: false,
            alreadyRequestedBefore: true,
            requestResult: true
        )
        XCTAssertEqual(d, .proceed)
    }

    func testDecideAlreadyRequestedDeniedReturnsDenied() {
        let d = ScreenCapturePermission.decide(
            preflightGranted: false,
            alreadyRequestedBefore: true,
            requestResult: false
        )
        XCTAssertEqual(d, .denied)
    }

    // MARK: - isGranted with injected preflight

    func testIsGrantedReturnsTrueWhenPreflightTrue() {
        let result = ScreenCapturePermission.isGranted(preflight: { true })
        XCTAssertTrue(result)
    }

    func testIsGrantedReturnsFalseWhenPreflightFalse() {
        let result = ScreenCapturePermission.isGranted(preflight: { false })
        XCTAssertFalse(result)
    }

    // MARK: - requestAccessIfNeeded with injected closures

    func testRequestAccessIfNeededReturnsTrueWhenCheckAccessReturnsProceed() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let result = ScreenCapturePermission.requestAccessIfNeeded(
            userDefaults: defaults,
            preflight: { true },
            request: { false }
        )
        XCTAssertTrue(result)
    }

    func testRequestAccessIfNeededReturnsFalseWhenDenied() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        // Mark as already requested so second check returns .denied
        defaults.set(true, forKey: "ScreenCapturePermissionAlreadyRequested")

        let result = ScreenCapturePermission.requestAccessIfNeeded(
            userDefaults: defaults,
            preflight: { false },
            request: { false }
        )
        XCTAssertFalse(result)
    }

    func testRequestAccessIfNeededReturnsFalseWhenPromptShown() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let result = ScreenCapturePermission.requestAccessIfNeeded(
            userDefaults: defaults,
            preflight: { false },
            request: { false } // first call -> .promptShownWaitForUser
        )
        XCTAssertFalse(result)
    }

    // MARK: - Decision Equatable

    func testDecisionEquatable() {
        XCTAssertEqual(ScreenCapturePermission.Decision.proceed, .proceed)
        XCTAssertEqual(ScreenCapturePermission.Decision.denied, .denied)
        XCTAssertEqual(ScreenCapturePermission.Decision.promptShownWaitForUser, .promptShownWaitForUser)
        XCTAssertNotEqual(ScreenCapturePermission.Decision.proceed, .denied)
        XCTAssertNotEqual(ScreenCapturePermission.Decision.proceed, .promptShownWaitForUser)
        XCTAssertNotEqual(ScreenCapturePermission.Decision.denied, .promptShownWaitForUser)
    }

    // MARK: - Helpers

    private func makeIsolatedDefaults() -> (String, UserDefaults) {
        let name = "TranslatZTests-SCPerm-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return (name, d)
    }
}
