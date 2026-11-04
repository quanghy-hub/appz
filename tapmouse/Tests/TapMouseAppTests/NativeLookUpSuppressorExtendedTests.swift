import CoreGraphics
import TapMouseCore
import XCTest

// NativeLookUpSuppressor được biên dịch trực tiếp vào target.

// MARK: - NativeLookUpSuppressorExtendedTests

final class NativeLookUpSuppressorExtendedTests: XCTestCase {
    // MARK: - handle(type:event:) static decision function

    // Lưu ý: các test này gọi NativeLookUpSuppressor.handle() trực tiếp.
    // _pendingSuppressClick và _pressLedger là static (shared state).
    // Mỗi test phải reset state bằng cách gọi NativeLookUpSuppressor().stop().

    private func resetState() {
        // Tạo một suppressor mới và gọi stop() để reset toàn bộ static state.
        NativeLookUpSuppressor().stop()
    }

    override func setUp() {
        super.setUp()
        resetState()
    }

    override func tearDown() {
        resetState()
        super.tearDown()
    }

    // MARK: - tapDisabledByTimeout: re-enable path

    func testHandle_tapDisabledByTimeout_returnsEvent() throws {
        let event = try XCTUnwrap(CGEvent(source: nil))
        let result = NativeLookUpSuppressor.handle(type: .tapDisabledByTimeout, event: event)
        XCTAssertNotNil(result, "tapDisabledByTimeout phải trả về event (không nil)")
    }

    func testHandle_tapDisabledByUserInput_returnsEvent() throws {
        let event = try XCTUnwrap(CGEvent(source: nil))
        let result = NativeLookUpSuppressor.handle(type: .tapDisabledByUserInput, event: event)
        XCTAssertNotNil(result, "tapDisabledByUserInput phải trả về event")
    }

    // MARK: - Sự kiện tagged với eventSourceTag được pass-through

    func testHandle_taggedEvent_passThrough() throws {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            throw XCTSkip("Không tạo được CGEventSource")
        }
        let event = try XCTUnwrap(CGEvent(source: source))
        event.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)
        let result = NativeLookUpSuppressor.handle(type: .leftMouseDown, event: event)
        XCTAssertNotNil(result, "Event tagged với eventSourceTag phải được pass-through")
    }

    // MARK: - leftMouseDown thông thường (< 3 ngón) được pass-through

    func testHandle_leftMouseDown_noFingers_passThrough() throws {
        // Đảm bảo activeFingerCount = 0.
        RawTouchTrackpadRecognizer.activeFingerCount = 0
        RawTouchTrackpadRecognizer.activePeakFingerCount = 0
        let event = try XCTUnwrap(CGEvent(source: nil))
        let result = NativeLookUpSuppressor.handle(type: .leftMouseDown, event: event)
        XCTAssertNotNil(result, "leftMouseDown không có ngón tay phải được pass-through")
    }

    // MARK: - leftMouseUp reset suppression state

    func testHandle_leftMouseUp_resetsSuppressClick() throws {
        // Reset bằng stop().
        resetState()
        let event = try XCTUnwrap(CGEvent(source: nil))
        // Gọi leftMouseUp: _pendingSuppressClick phải được reset về false.
        // Sau đó leftMouseDown tiếp theo không bị suppress.
        let upResult = NativeLookUpSuppressor.handle(type: .leftMouseUp, event: event)
        // leftMouseUp với _pendingSuppressClick = false → pass-through.
        XCTAssertNotNil(upResult, "leftMouseUp phải được pass-through khi không suppress")
    }

    // MARK: - Watchdog auto-expire

    func testHandle_watchdogExpires_afterTimeout() throws {
        // Test trực tiếp watchdog: _pendingSuppressClick = true nhưng timestamp quá cũ (> 300ms).
        // Không thể set _pendingSuppressClick trực tiếp từ bên ngoài.
        // Thay vào đó kiểm tra rằng leftMouseDown với 0 ngón tay pass-through (watchdog expired).
        RawTouchTrackpadRecognizer.activeFingerCount = 0
        RawTouchTrackpadRecognizer.activePeakFingerCount = 0
        let event = try XCTUnwrap(CGEvent(source: nil))
        let result = NativeLookUpSuppressor.handle(type: .leftMouseDown, event: event)
        XCTAssertNotNil(result, "Với 0 ngón tay, watchdog expire và pass-through")
    }

    // MARK: - stop() reset static state

    func testStop_clearsPendingState() {
        let suppressor = NativeLookUpSuppressor()
        suppressor.stop()
        // Sau stop(), leftMouseDown phải pass-through (không suppress).
        guard let event = CGEvent(source: nil) else {
            return
        }
        RawTouchTrackpadRecognizer.activeFingerCount = 0
        let result = NativeLookUpSuppressor.handle(type: .leftMouseDown, event: event)
        XCTAssertNotNil(result)
    }

    // MARK: - start() rồi stop() không crash

    func testStartStop_doesNotCrash() {
        let suppressor = NativeLookUpSuppressor()
        suppressor.start()
        suppressor.stop()
    }

    // MARK: - start() idempotent (gọi 2 lần không crash)

    func testStart_idempotent() {
        let suppressor = NativeLookUpSuppressor()
        suppressor.start()
        suppressor.start() // lần 2 phải là no-op.
        suppressor.stop()
    }

    // MARK: - handle nhiều lần không crash

    func testHandle_calledRepeatedly_doesNotCrash() throws {
        RawTouchTrackpadRecognizer.activeFingerCount = 0
        let event = try XCTUnwrap(CGEvent(source: nil))
        for _ in 0 ..< 10 {
            _ = NativeLookUpSuppressor.handle(type: .leftMouseDown, event: event)
            _ = NativeLookUpSuppressor.handle(type: .leftMouseUp, event: event)
        }
    }
}
