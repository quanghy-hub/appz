@testable import TranslatZ
import XCTest

@MainActor
final class AccessibilityPermissionBannerTests: XCTestCase {
    func testPermissionStringsDefaultValues() {
        XCTAssertEqual(
            AccessibilityPermissionStrings.description(hasAccessibility: false, hasScreenCapture: false),
            "Cần cấp quyền Trợ năng & Ghi màn hình để dịch tức thì."
        )

        XCTAssertEqual(
            AccessibilityPermissionStrings.description(hasAccessibility: false, hasScreenCapture: true),
            "Cần quyền Trợ năng để đọc chữ bôi đen."
        )

        XCTAssertEqual(
            AccessibilityPermissionStrings.description(hasAccessibility: true, hasScreenCapture: false),
            "Cần quyền Ghi màn hình để chụp & OCR."
        )

        XCTAssertEqual(
            AccessibilityPermissionStrings.grantButtonTitle,
            "Cấp quyền"
        )
    }
}
