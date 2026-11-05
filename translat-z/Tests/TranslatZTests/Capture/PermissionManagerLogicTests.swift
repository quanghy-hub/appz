import AppKit
import AppzPermissions
@testable import TranslatZ
import XCTest

private struct MockChecker: PermissionChecking {
    let screenCaptureGranted: Bool
    let accessibilityGranted: Bool

    func isGranted(for type: MacPermissionType) -> Bool {
        switch type {
        case .screenCapture:
            screenCaptureGranted
        case .accessibility:
            accessibilityGranted
        default:
            false
        }
    }

    func request(for _: MacPermissionType) {}
}

final class PermissionManagerLogicTests: XCTestCase {
    @MainActor
    func testAllGrantedWhenBothGranted() {
        let checker = MockChecker(screenCaptureGranted: true, accessibilityGranted: true)
        let manager = PermissionManager(checker: checker)

        XCTAssertTrue(manager.hasScreenCapture)
        XCTAssertTrue(manager.hasAccessibility)
        XCTAssertTrue(manager.allGranted)
        XCTAssertFalse(manager.anyMissing)
    }

    @MainActor
    func testAnyMissingWhenScreenCaptureMissing() {
        let checker = MockChecker(screenCaptureGranted: false, accessibilityGranted: true)
        let manager = PermissionManager(checker: checker)

        XCTAssertFalse(manager.hasScreenCapture)
        XCTAssertTrue(manager.hasAccessibility)
        XCTAssertFalse(manager.allGranted)
        XCTAssertTrue(manager.anyMissing)
    }

    @MainActor
    func testAnyMissingWhenAccessibilityMissing() {
        let checker = MockChecker(screenCaptureGranted: true, accessibilityGranted: false)
        let manager = PermissionManager(checker: checker)

        XCTAssertTrue(manager.hasScreenCapture)
        XCTAssertFalse(manager.hasAccessibility)
        XCTAssertFalse(manager.allGranted)
        XCTAssertTrue(manager.anyMissing)
    }

    @MainActor
    func testAnyMissingWhenBothMissing() {
        let checker = MockChecker(screenCaptureGranted: false, accessibilityGranted: false)
        let manager = PermissionManager(checker: checker)

        XCTAssertFalse(manager.hasScreenCapture)
        XCTAssertFalse(manager.hasAccessibility)
        XCTAssertFalse(manager.allGranted)
        XCTAssertTrue(manager.anyMissing)
    }
}
