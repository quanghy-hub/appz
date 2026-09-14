import AppKit
@testable import TranslatZ
import XCTest

final class PermissionManagerTests: XCTestCase {
    @MainActor
    func testPermissionManagerInitialState() {
        let manager = PermissionManager.shared
        manager.checkPermissions()

        // Verify computed logic
        if manager.hasScreenCapture && manager.hasAccessibility {
            XCTAssertTrue(manager.allGranted)
            XCTAssertFalse(manager.anyMissing)
        } else {
            XCTAssertFalse(manager.allGranted)
            XCTAssertTrue(manager.anyMissing)
        }
    }

    @MainActor
    func testMonitoringStartAndStop() {
        let manager = PermissionManager.shared
        manager.startMonitoring(interval: 0.1)
        XCTAssertTrue(manager.isMonitoring)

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
