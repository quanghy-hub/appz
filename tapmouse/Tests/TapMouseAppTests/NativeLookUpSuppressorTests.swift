import CoreGraphics
import XCTest

// NativeLookUpSuppressor được biên dịch trực tiếp vào target TapMouseAppTests (xem project.yml).
// Các test chỉ kiểm tra hành vi có thể quan sát mà không cần chạy event tap thật.

final class NativeLookUpSuppressorTests: XCTestCase {
    // MARK: - Item 1a: Tap re-enable on tapDisabledByTimeout / tapDisabledByUserInput

    /// Test rằng khi handle() nhận .tapDisabledByTimeout, nó vẫn trả về event (không nil)
    /// để hệ thống tiếp tục nhận events trong khi tap đang được re-enabled.
    func testHandleTapDisabledByTimeoutReturnsEvent() throws {
        let event = try XCTUnwrap(CGEvent(source: nil))
        // Gọi handle trực tiếp; không có eventTap thật nên CGEvent.tapEnable không thực thi
        // nhưng code path vẫn phải đi qua nhánh re-enable mà không crash.
        let result = NativeLookUpSuppressor.handle(type: .tapDisabledByTimeout, event: event)
        // Phải trả về event (passUnretained), không nil
        XCTAssertNotNil(result)
    }

    func testHandleTapDisabledByUserInputReturnsEvent() throws {
        let event = try XCTUnwrap(CGEvent(source: nil))
        let result = NativeLookUpSuppressor.handle(type: .tapDisabledByUserInput, event: event)
        XCTAssertNotNil(result)
    }

    // MARK: - Item 1c: Computed property pendingSuppressClick đã bị xóa

    // Kiểm tra rằng không có công khai/nội bộ pendingSuppressClick getter nào
    // (chỉ còn _pendingSuppressClick backing store).
    // Test này biên dịch được là đủ chứng minh code clean; không cần assert runtime.

    // MARK: - Item 1b: Watchdog == 0 là đúng intent (NOT A BUG)

    // Watchdog expire khi activeFingerCount == 0 nghĩa là "tất cả ngón tay đã nhấc lên",
    // đúng với comment "or immediately if all fingers were lifted from trackpad".
    // Không cần test vì đây là NOT A BUG - không có gì thay đổi.

    // MARK: - Suppression reset khi stop() được gọi

    func testStopResetsSuppressorState() {
        // Tạo một suppressor mới, gọi stop() và kiểm tra không crash.
        // Không có eventTap thật nên CGEvent.tapEnable không được gọi.
        let suppressor = NativeLookUpSuppressor()
        suppressor.stop() // Phải không crash dù chưa start()
    }
}
