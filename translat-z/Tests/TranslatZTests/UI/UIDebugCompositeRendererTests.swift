import AppKit
@testable import TranslatZ
import XCTest

final class UIDebugCompositeRendererTests: XCTestCase {
    @MainActor
    func testUIDebugCompositeRendererProducesImageWithTable() {
        let baseImage = TestHelpers.makeTestImage(width: 80, height: 40)
        let issues = [
            UIDebugIssue(
                number: 1,
                normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.4),
                note: "Logo is misaligned. Shift 10px right."
            ),
            UIDebugIssue(
                number: 2,
                normalizedRect: CGRect(x: 0.45, y: 0.2, width: 0.4, height: 0.5),
                note: ""
            ),
        ]

        let draft = UIDebugCaptureDraft(image: baseImage, issues: issues)
        let rendered = UIDebugCompositeRenderer.renderPNG(draft: draft)

        XCTAssertNotNil(rendered?.data)
        XCTAssertGreaterThan(rendered?.image.size.width ?? 0, baseImage.size.width)
        XCTAssertGreaterThan(rendered?.image.size.height ?? 0, baseImage.size.height)
    }
}
