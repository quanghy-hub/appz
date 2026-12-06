import XCTest

@MainActor
final class AccessibilityPermissionBannerTests: XCTestCase {
    func testPermissionStringsDefaultValues() {
        XCTAssertEqual(
            AccessibilityPermissionStrings.description(hasAccessibility: false, hasScreenCapture: false),
            "Accessibility & Screen Recording permissions are required for instant translation."
        )

        XCTAssertEqual(
            AccessibilityPermissionStrings.description(hasAccessibility: false, hasScreenCapture: true),
            "Accessibility permission is required to read selected text."
        )

        XCTAssertEqual(
            AccessibilityPermissionStrings.description(hasAccessibility: true, hasScreenCapture: false),
            "Screen Recording permission is required to capture & OCR."
        )

        XCTAssertEqual(
            AccessibilityPermissionStrings.grantButtonTitle,
            "Grant Permission"
        )
    }
}
