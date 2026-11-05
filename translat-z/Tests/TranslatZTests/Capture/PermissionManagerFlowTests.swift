import AppKit
import AppzPermissions
import XCTest

/// Additional flow tests for PermissionManager covering paths not in existing tests:
/// - checkPermissions() does not crash with a fake checker
/// - startMonitoring / stopMonitoring cycle with fake checker
/// - screenCaptureItem and accessibilityItem static constants have expected values
/// - allGranted / anyMissing computed properties under various checker states
/// - isMonitoring reflects coordinator state correctly
final class PermissionManagerFlowTests: XCTestCase {
    // MARK: - static PermissionItem constants

    @MainActor
    func testScreenCaptureItemHasExpectedID() {
        XCTAssertEqual(PermissionManager.screenCaptureItem.id, "screenCapture")
    }

    @MainActor
    func testScreenCaptureItemTypeIsScreenCapture() {
        XCTAssertEqual(PermissionManager.screenCaptureItem.type, .screenCapture)
    }

    @MainActor
    func testScreenCaptureItemIsRequired() {
        XCTAssertTrue(PermissionManager.screenCaptureItem.isRequired)
    }

    @MainActor
    func testAccessibilityItemHasExpectedID() {
        XCTAssertEqual(PermissionManager.accessibilityItem.id, "accessibility")
    }

    @MainActor
    func testAccessibilityItemTypeIsAccessibility() {
        XCTAssertEqual(PermissionManager.accessibilityItem.type, .accessibility)
    }

    @MainActor
    func testAccessibilityItemIsRequired() {
        XCTAssertTrue(PermissionManager.accessibilityItem.isRequired)
    }

    // MARK: - checkPermissions with fake checker

    @MainActor
    func testCheckPermissionsDoesNotCrashWithFakeChecker() {
        let manager = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: true))
        manager.checkPermissions()
        // If we reach here without crashing the test passes
        XCTAssertTrue(manager.allGranted)
    }

    @MainActor
    func testCheckPermissionsWithBothDenied() {
        let manager = PermissionManager(checker: FakeChecker(screenCapture: false, accessibility: false))
        manager.checkPermissions()
        XCTAssertFalse(manager.allGranted)
        XCTAssertTrue(manager.anyMissing)
    }

    // MARK: - monitoring lifecycle

    @MainActor
    func testIsMonitoringFalseByDefault() {
        let manager = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: true))
        XCTAssertFalse(manager.isMonitoring)
    }

    @MainActor
    func testStartMonitoringSetsTrueAndStopMonitoringSetsFalse() {
        let manager = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: true))

        manager.startMonitoring(interval: 10.0)
        XCTAssertTrue(manager.isMonitoring)

        manager.stopMonitoring()
        XCTAssertFalse(manager.isMonitoring)
    }

    @MainActor
    func testStartMonitoringCanBeCalledTwiceWithoutCrash() {
        let manager = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: true))
        manager.startMonitoring(interval: 10.0)
        manager.startMonitoring(interval: 10.0) // second call should not crash
        XCTAssertTrue(manager.isMonitoring)
        manager.stopMonitoring()
    }

    @MainActor
    func testStopMonitoringWhenNotMonitoringDoesNotCrash() {
        let manager = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: true))
        manager.stopMonitoring() // called without start – must not crash
        XCTAssertFalse(manager.isMonitoring)
    }

    // MARK: - hasScreenCapture / hasAccessibility computed properties

    @MainActor
    func testHasScreenCaptureReflectsCheckerResult() {
        let granted = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: false))
        let denied = PermissionManager(checker: FakeChecker(screenCapture: false, accessibility: false))

        XCTAssertTrue(granted.hasScreenCapture)
        XCTAssertFalse(denied.hasScreenCapture)
    }

    @MainActor
    func testHasAccessibilityReflectsCheckerResult() {
        let granted = PermissionManager(checker: FakeChecker(screenCapture: false, accessibility: true))
        let denied = PermissionManager(checker: FakeChecker(screenCapture: false, accessibility: false))

        XCTAssertTrue(granted.hasAccessibility)
        XCTAssertFalse(denied.hasAccessibility)
    }

    @MainActor
    func testAllGrantedRequiresBothPermissions() {
        let onlyScreen = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: false))
        let onlyAccess = PermissionManager(checker: FakeChecker(screenCapture: false, accessibility: true))
        let both = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: true))
        let none = PermissionManager(checker: FakeChecker(screenCapture: false, accessibility: false))

        XCTAssertFalse(onlyScreen.allGranted)
        XCTAssertFalse(onlyAccess.allGranted)
        XCTAssertTrue(both.allGranted)
        XCTAssertFalse(none.allGranted)
    }

    @MainActor
    func testAnyMissingIsTrueUnlessAllGranted() {
        let both = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: true))
        let onlyScreen = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: false))

        XCTAssertFalse(both.anyMissing)
        XCTAssertTrue(onlyScreen.anyMissing)
    }

    // MARK: - coordinator mirrors the checker

    @MainActor
    func testCoordinatorReflectsTheCheckerPerPermission() {
        let manager = PermissionManager(checker: FakeChecker(screenCapture: true, accessibility: false))
        XCTAssertTrue(manager.coordinator.isGranted(for: PermissionManager.screenCaptureItem))
        XCTAssertFalse(manager.coordinator.isGranted(for: PermissionManager.accessibilityItem))
    }
}

// MARK: - FakeChecker

private struct FakeChecker: PermissionChecking {
    let screenCapture: Bool
    let accessibility: Bool

    func isGranted(for type: MacPermissionType) -> Bool {
        switch type {
        case .screenCapture: screenCapture
        case .accessibility: accessibility
        default: false
        }
    }

    func request(for _: MacPermissionType) {}
}
