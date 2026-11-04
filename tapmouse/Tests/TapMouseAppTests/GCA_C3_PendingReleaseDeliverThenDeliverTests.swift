import CoreGraphics
import Foundation
import TapMouseCore
import XCTest

// MARK: - GCA C3: .deliverThenDeliver path must call processLogicalButtonUp

/// C3: Khi normalizer trả về .deliverThenDeliver (DOWN mới khi UP cũ còn pending),
/// pendingReleaseDecisions không được set cho UP cũ bởi vì processLogicalButtonUp
/// chưa bao giờ được gọi trong path này (chỉ gọi từ flushPendingRelease).
/// Hậu quả: mappingEngine.activePrimaryButton vẫn set sau khi UP được deliver,
/// scroll tiếp theo bị treat như hold-combo secondary thay vì scroll thường.
final class GCAC3DeliverThenDeliverTests: XCTestCase {
    private var scheduler: ManualScheduler!
    private var poster: CapturingEventPoster!

    override func setUp() {
        super.setUp()
        scheduler = ManualScheduler()
        poster = CapturingEventPoster()
    }

    // C3: sau khi .deliverThenDeliver path chạy, activePrimaryButton phải nil.
    // Scenario: button middle có single-click mapping (kích normalizer), DOWN+UP nhanh
    // (UP → delayRelease), ngay lập tức DOWN thứ hai → deliverThenDeliver path.
    // Sau đó scroll phải KHÔNG bị consume bởi hold-combo.
    func testC3_deliverThenDeliver_mappingEngineReleasedBeforeDelivery() throws {
        // Cần button được normalizer quản lý: middle với single enabled
        // Và middle KHÔNG phải hold-combo primary → shouldNormalize = true
        let holdSettings = makeHoldSettings(button: .right, enabled: false)
        let buttonSettings = makeButtonSettings(
            button: .middle,
            singleEnabled: true,
            singleAction: .noAction,
            doubleEnabled: false,
            doubleClickWindowMS: 300,
            minimumDoubleClickIntervalMS: 80 // bật normalizer grace period
        )
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: scheduler,
            poster: poster
        )

        let pt = CGPoint(x: 100, y: 100)

        // DOWN 1
        let down1 = try XCTUnwrap(makeMouseDown(.otherMouseDown, at: pt, buttonNum: MouseButton.middle.rawValue))
        ctrl.handleForTesting(type: .otherMouseDown, event: down1)

        // UP 1 → normalizer: .delayRelease (UP held in pendingReleaseEvents, timer scheduled)
        let up1 = try XCTUnwrap(makeMouseUp(.otherMouseUp, at: pt, buttonNum: MouseButton.middle.rawValue))
        ctrl.handleForTesting(type: .otherMouseUp, event: up1)

        // DOWN 2 ngay lập tức (< gracePeriod) → normalizer: .deliverThenDeliver
        // Điều này kích hoạt path: cancelPendingRelease + deliver pending UP + deliver new DOWN
        let down2 = try XCTUnwrap(makeMouseDown(.otherMouseDown, at: pt, buttonNum: MouseButton.middle.rawValue))
        ctrl.handleForTesting(type: .otherMouseDown, event: down2)

        // Tại đây: nếu C3 là bug, activePrimaryButton vẫn set → scroll bị consume
        // Nếu fix đúng, activePrimaryButton = nil → scroll pass through

        // Gửi scroll: phải KHÔNG bị consume bởi hold-combo (hold-combo right disabled)
        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 3))
        let scrollConsumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)

        // Scroll phải pass through (không bị consume)
        XCTAssertFalse(scrollConsumed,
                       "C3: scroll sau deliverThenDeliver phải pass through (activePrimaryButton phải nil)")
    }
}
