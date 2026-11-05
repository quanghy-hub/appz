import AppKit
import XCTest

/// Tests for PermissionWindowController show/close/shared lifetime.
@MainActor
final class PermissionWindowControllerTests: XCTestCase {
    // MARK: - Shared singleton lifetime

    func testSharedReturnsSameInstance() {
        let a = PermissionWindowController.shared
        let b = PermissionWindowController.shared
        XCTAssertTrue(a === b, "shared must return the same instance")
    }

    func testSharedIsPermissionWindowController() {
        XCTAssertTrue(PermissionWindowController.shared is PermissionWindowController)
    }

    // MARK: - Initialisation

    func testInitDoesNotThrow() {
        // PermissionWindowController.init() is public – verify it constructs cleanly
        let controller = PermissionWindowController()
        XCTAssertNotNil(controller)
    }

    func testInitIsWindowController() {
        let controller = PermissionWindowController()
        XCTAssertTrue(controller is NSWindowController)
    }

    // MARK: - window property

    func testWindowPropertyDelegatesToInternalController() {
        // The window getter returns the internal AppzPermissionWindowController's window.
        // Before show() is called it may be nil or a real window depending on the
        // AppzPermissionWindowController implementation – we just verify it doesn't crash.
        let controller = PermissionWindowController()
        _ = controller.window // must not crash
    }

    func testWindowSetterDoesNotCrash() {
        let controller = PermissionWindowController()
        controller.window = nil // must not crash
    }

    // MARK: - show() / close()

    func testShowDoesNotCrash() {
        // show() calls AppzPermissionWindowController.show(coordinator:).
        // We verify it doesn't crash in a headless test environment.
        let controller = PermissionWindowController()
        controller.show() // must not crash
    }

    func testShowTwiceDoesNotCrash() {
        let controller = PermissionWindowController()
        controller.show()
        controller.show()
    }

    func testShowThenCloseDoesNotCrash() {
        let controller = PermissionWindowController()
        controller.show()
        controller.window?.close()
    }

    // MARK: - Shared show does not crash

    func testSharedShowDoesNotCrash() {
        PermissionWindowController.shared.show()
    }
}
