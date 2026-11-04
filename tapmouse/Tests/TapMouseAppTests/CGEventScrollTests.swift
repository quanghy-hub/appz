import CoreGraphics
import XCTest

/// Smoke test cho target TapMouseAppTests: chạy code thật của lớp app (CGEvent+Extensions)
/// mà không cần host app hay event tap.
final class CGEventScrollTests: XCTestCase {
    private func scrollEvent(_ delta: Int32) -> CGEvent? {
        CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0)
    }

    func testVerticalScrollDirectionFollowsDeltaSign() throws {
        let up = try XCTUnwrap(scrollEvent(3))
        let down = try XCTUnwrap(scrollEvent(-3))
        XCTAssertEqual(up.verticalScrollDirection(), 1)
        XCTAssertEqual(down.verticalScrollDirection(), -1)
    }
}
