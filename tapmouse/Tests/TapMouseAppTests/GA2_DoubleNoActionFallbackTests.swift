import CoreGraphics
import Foundation
import TapMouseCore
import XCTest

// MARK: - GA2: STOPPED — existing test conflicts with the fix

// GA2 phân tích: ButtonClickActionRecognizer.buttonUp — khi double được arm (enabled=true)
// nhưng không có executable action (ví dụ `.noAction`), UP2 trong cửa sổ double sẽ
// không làm gì cả → click bị nuốt (nhánh line ~154: `if let doubleClickAction { ... }` else nothing).
//
// Trạng thái: STOPPED — sửa behavior trong ButtonClickActionRecognizer.swift (thêm else branch)
// làm hỏng ButtonClickActionRecognizerBugTests.testB2_DoubleArmedNoActionDoubleClickDoesNotFireActionRunner
// vốn không thể sửa (existing test, read-only). Test đó assert ĐÚNG behavior bug (count == 0).
// Mâu thuẫn: STATE_MACHINE.md nói "fallback SINGLE"; test cũ nói "không fire gì".
// Cần lead review để quyết định behavior canonical trước khi sửa.
//
// File này chỉ chứa control test (không test behavior mới) để không break suite.

final class GA2DoubleNoActionFallbackTests: XCTestCase {
    /// placeholder để file biên dịch được; không có test thật để tránh conflict
    func testGA2_placeholder_fileCompiles() {
        // GA2 bị STOP — xem comment ở đầu file
        XCTAssertTrue(true)
    }
}
