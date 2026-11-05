import AppKit
import AppzPermissions
import XCTest

private struct StubPermissionChecker: PermissionChecking {
    var screenCapture: Bool
    var accessibility: Bool
    func isGranted(for type: MacPermissionType) -> Bool {
        switch type {
        case .screenCapture: screenCapture
        case .accessibility: accessibility
        default: false
        }
    }

    func request(for _: MacPermissionType) {}
}

final class PermissionManagerTests: XCTestCase {
    @MainActor
    func testPermissionManagerAllGranted() {
        let checker = StubPermissionChecker(screenCapture: true, accessibility: true)
        let manager = PermissionManager(checker: checker)
        manager.checkPermissions()
        XCTAssertTrue(manager.hasScreenCapture)
        XCTAssertTrue(manager.hasAccessibility)
        XCTAssertTrue(manager.allGranted)
        XCTAssertFalse(manager.anyMissing)
    }

    @MainActor
    func testPermissionManagerAnyMissing() {
        let checker = StubPermissionChecker(screenCapture: false, accessibility: true)
        let manager = PermissionManager(checker: checker)
        manager.checkPermissions()
        XCTAssertFalse(manager.allGranted)
        XCTAssertTrue(manager.anyMissing)
    }

    @MainActor
    func testMonitoringStartAndStop() {
        let checker = StubPermissionChecker(screenCapture: true, accessibility: true)
        let manager = PermissionManager(checker: checker)
        manager.startMonitoring(interval: 0.1)
        XCTAssertTrue(manager.isMonitoring)
        addTeardownBlock { [weak manager] in
            Task { @MainActor in manager?.stopMonitoring() }
        }
        manager.stopMonitoring()
        XCTAssertFalse(manager.isMonitoring)
    }

    @MainActor
    func testPermissionWindowControllerInstantiation() {
        let controller = PermissionWindowController.shared
        XCTAssertNotNil(controller.window)
        XCTAssertEqual(controller.window?.level, .floating)
    }
}
