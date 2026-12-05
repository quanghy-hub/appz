import CoreGraphics
import Foundation
@testable import TapMouseCore
import XCTest

/// Khóa các invariant của `Sources/TapMouseCore/STATE_MACHINE.md`.
/// Mỗi test = một quy tắc bất biến của FSM. Sửa constant mà fail test này nghĩa là
/// đang phá nguyên tắc đã chốt — phải sửa STATE_MACHINE.md + lý do trong cùng commit.
///
/// Cổng thực thi của I2/I3/I4/I6/I7/I9/I11: `TapMouseCore/PressGestureExclusion`;
/// I8/I10: `TapMouseCore/PressLedger` (+ `ReleaseOnTeardown`).
final class StateMachineInvariantsTests: XCTestCase {
    // MARK: - I2: replay = DOWN ngay, UP hoãn 40ms, không bao giờ atomic

    // I2: Replay phải tách UP khỏi DOWN. Giá trị 0 nghĩa là atomic (điều cấm — menu zombie).
    func testNativeClickUpSplitDelayNeverAtomic() {
        XCTAssertEqual(TapMouseConstants.nativeClickUpSplitDelay, 0.04, accuracy: 0.0001)
        XCTAssertGreaterThan(
            TapMouseConstants.nativeClickUpSplitDelay, 0,
            "Replay down+up atomic làm NSMenu tracking thoát ngay → menu zombie"
        )
    }

    // I2: Timestamp lệch pha giữa native down và up (được cộng khi post UP hoãn).
    func testNativeClickTimestampOffsetNonZero() {
        XCTAssertGreaterThan(TapMouseConstants.nativeClickTimestampOffset, 0)
    }

    /// I2: kế hoạch replay mặc định = DOWN ngay + UP hoãn 40ms, không atomic.
    func testReplayPlanPostsDownImmediatelyAndDefersUp() {
        let plan = PressGestureExclusion.NativeClickReplayPlan()
        XCTAssertEqual(plan.postDownDelay, 0, "DOWN phải post ngay")
        XCTAssertEqual(plan.postUpDelay, TapMouseConstants.nativeClickUpSplitDelay, accuracy: 0.0001)
        XCTAssertFalse(plan.isAtomic, "I2: down+up không bao giờ cùng batch")
        XCTAssertGreaterThan(plan.timestampOffset, 0, "Timestamp UP phải lệch DOWN")
    }

    /// I2: cấu hình sai (0/âm/quá nhỏ/NaN/inf) không thể biến replay thành atomic — cổng Core nâng
    /// delay lên `minimumUpSplitDelay`.
    func testReplayPlanCannotBeConfiguredAtomic() {
        let candidates: [TimeInterval] = [0, -1, -0.04, 0.0001, .nan, .infinity, -.infinity, 1e-9]
        for candidate in candidates {
            let plan = PressGestureExclusion.NativeClickReplayPlan(upSplitDelay: candidate)
            XCTAssertGreaterThanOrEqual(
                plan.postUpDelay,
                PressGestureExclusion.NativeClickReplayPlan.minimumUpSplitDelay,
                "upSplitDelay=\(candidate) phải bị nâng lên ngưỡng tối thiểu"
            )
            XCTAssertFalse(plan.isAtomic, "upSplitDelay=\(candidate) không được tạo replay atomic")
        }
        XCTAssertEqual(
            PressGestureExclusion.NativeClickReplayPlan(upSplitDelay: 0).postUpDelay,
            PressGestureExclusion.NativeClickReplayPlan.minimumUpSplitDelay,
            accuracy: 1e-12
        )
        // Lệch timestamp 0 cũng bị nâng: UP phải luôn sau DOWN.
        XCTAssertGreaterThan(PressGestureExclusion.NativeClickReplayPlan(timestampOffset: 0).timestampOffset, 0)
    }

    /// I2: DOWN và UP của replay rơi vào hai lượt scheduler khác nhau (không cùng batch).
    func testReplayDownAndUpLandInDifferentSchedulerTicks() {
        let simulator = ReplaySimulator()
        simulator.post()

        XCTAssertEqual(simulator.downs, 1, "DOWN phải post ngay")
        XCTAssertEqual(simulator.ups, 0, "I2: UP chưa được post trong cùng batch")

        simulator.scheduler.advance(by: PressGestureExclusion.NativeClickReplayPlan.minimumUpSplitDelay)
        XCTAssertEqual(simulator.ups, 0, "UP chỉ post sau đúng delay tách")

        simulator.scheduler.advance(by: TapMouseConstants.nativeClickUpSplitDelay)
        XCTAssertEqual(simulator.downs, 1)
        XCTAssertEqual(simulator.ups, 1, "UP phải post đúng một lần, sau khi tách khỏi DOWN")
        XCTAssertEqual(simulator.scheduler.pendingCount, 0)
    }

    // MARK: - I3: drag chỉ công nhận khi ≥ 10pt

    // I3: Ngưỡng drag thật ≥ 10pt và phải lớn hơn vùng chống nhiễu bounce (4pt),
    // nếu không rung tay bounce sẽ luôn vượt ngưỡng drag → menu mở nhầm khi định combo.
    func testDragActivationDistanceThreshold() {
        XCTAssertEqual(TapMouseConstants.dragActivationDistance, 10.0)
        XCTAssertGreaterThan(
            TapMouseConstants.dragActivationDistance,
            TapMouseConstants.maximumBounceDistance,
            "Ngưỡng drag phải > vùng bounce, không thì tách bạch combo/menu mất ý nghĩa"
        )
    }

    /// I3: dưới 10pt bị nuốt (không post native down), từ 10pt mới là drag.
    func testActivatesDragOnlyAtOrAboveTenPoints() {
        let below: [Double] = [0, 0.5, 3, 4, 9.9, 9.999]
        for distance in below {
            XCTAssertFalse(
                PressGestureExclusion.activatesDrag(distance: distance),
                "distance=\(distance)pt phải bị nuốt (dưới \(TapMouseConstants.dragActivationDistance)pt)"
            )
        }
        let atOrAbove: [Double] = [10, 10.001, 36, 400]
        for distance in atOrAbove {
            XCTAssertTrue(
                PressGestureExclusion.activatesDrag(distance: distance),
                "distance=\(distance)pt phải công nhận drag"
            )
        }
        // Giá trị rác không bao giờ kích hoạt drag.
        for garbage in [Double.nan, .infinity, -1, -36] {
            XCTAssertFalse(PressGestureExclusion.activatesDrag(distance: garbage), "distance=\(garbage) không phải drag")
        }
    }

    // MARK: - I4: Double ON không action → SINGLE; bounce 0 = tắt, 5ms hợp lệ

    // I4: Chống nhiễu bounce — vùng 4pt quanh điểm DOWN, grace 30ms (0 = tắt filter).
    func testBounceFilterConstants() {
        XCTAssertEqual(TapMouseConstants.maximumBounceDistance, 4.0)
        XCTAssertEqual(TapMouseConstants.bounceGracePeriod, 0.03, accuracy: 0.0001)
    }

    /// I4: Double ON chưa gán action → fallback SINGLE (không nuốt cú bấm, không replay khi có SINGLE).
    func testDoubleArmedWithoutActionFallsBackToSingle() {
        XCTAssertEqual(
            PressGestureExclusion.resolutionAfterDoubleClick(hasDoubleAction: false, hasSingleAction: true),
            .runSingleAction,
            "I4: Double ON không action → SINGLE"
        )
        XCTAssertEqual(
            PressGestureExclusion.resolutionAfterDoubleClick(hasDoubleAction: false, hasSingleAction: false),
            .replayNativeClick,
            "I4: không action nào → replay native click"
        )
        XCTAssertEqual(
            PressGestureExclusion.resolutionAfterDoubleClick(hasDoubleAction: true, hasSingleAction: true),
            .runDoubleAction
        )
        XCTAssertEqual(
            PressGestureExclusion.resolutionAfterDoubleClick(hasDoubleAction: true, hasSingleAction: false),
            .runDoubleAction
        )
    }

    /// I4: Double OFF → SINGLE ngay; Double ON → chờ t2 (không chạy gì sớm hơn cửa sổ).
    func testShortClickResolutionRespectsDoubleArm() {
        XCTAssertEqual(
            PressGestureExclusion.resolutionAfterShortClick(doubleArmed: false, hasSingleAction: true),
            .runSingleAction
        )
        XCTAssertEqual(
            PressGestureExclusion.resolutionAfterShortClick(doubleArmed: false, hasSingleAction: false),
            .replayNativeClick
        )
        XCTAssertEqual(
            PressGestureExclusion.resolutionAfterShortClick(doubleArmed: true, hasSingleAction: true),
            .waitForSecondClick
        )
        XCTAssertEqual(
            PressGestureExclusion.resolutionAfterShortClick(doubleArmed: true, hasSingleAction: false),
            .waitForSecondClick
        )
    }

    /// I4: bounce filter tắt khi window hoặc khoảng cách = 0; 5ms là cửa sổ hợp lệ.
    func testBounceDownRuleHonoursDisabledAndFiveMillisecondWindow() {
        let distance = 1.0
        XCTAssertFalse(
            PressGestureExclusion.isBounceDown(
                sinceLastUp: 0.001, distance: distance, minimumDoubleClickInterval: 0, maximumBounceDistance: 4
            ),
            "window 0 = tắt filter"
        )
        XCTAssertFalse(
            PressGestureExclusion.isBounceDown(
                sinceLastUp: 0.001, distance: distance, minimumDoubleClickInterval: 0.08, maximumBounceDistance: 0
            ),
            "khoảng cách 0 = tắt filter vị trí"
        )
        XCTAssertTrue(
            PressGestureExclusion.isBounceDown(
                sinceLastUp: 0.004, distance: 4, minimumDoubleClickInterval: 0.005, maximumBounceDistance: 4
            ),
            "5ms là cửa sổ hợp lệ"
        )
        XCTAssertFalse(
            PressGestureExclusion.isBounceDown(
                sinceLastUp: 0.005, distance: 4, minimumDoubleClickInterval: 0.005, maximumBounceDistance: 4
            ),
            "Đúng bằng cửa sổ thì không còn là nhiễu (biên mở)"
        )
        XCTAssertFalse(
            PressGestureExclusion.isBounceDown(
                sinceLastUp: 0.004, distance: 4.1, minimumDoubleClickInterval: 0.08, maximumBounceDistance: 4
            ),
            "Ngoài vùng 4pt không phải nhiễu"
        )
        XCTAssertFalse(
            PressGestureExclusion.isBounceDown(
                sinceLastUp: .nan, distance: distance, minimumDoubleClickInterval: 0.08, maximumBounceDistance: 4
            )
        )
    }

    // MARK: - I6: sau native down posted → event đi native, không nuốt nữa

    /// I6: `dragForwarded` → mọi dragged đi native bất kể khoảng cách; không post native down lần hai.
    func testDraggedGoesNativeOnceDragForwarded() {
        for distance in [0.0, 3.0, 10.0, 500.0] {
            XCTAssertEqual(
                PressGestureExclusion.dragRoute(distance: distance, dragForwarded: true),
                .nativeForwarded,
                "I6: distance=\(distance) — app/menu đã giữ nút thì event phải đi native"
            )
        }
        XCTAssertEqual(
            PressGestureExclusion.dragRoute(distance: 36, dragForwarded: false),
            .activatedNativeDown
        )
    }

    /// I6: sau native down, combo và long hold không được giành cú bấm nữa (chỉ drag/native chạy tiếp).
    func testNothingClaimsThePressAfterNativeDown() {
        for incoming: PressGestureExclusion.Incoming in [.combo, .longHold] {
            XCTAssertTrue(
                PressGestureExclusion.blocks(incoming: incoming, dragForwarded: true, comboConsumed: false, longHoldFired: false),
                "I6/I1: \(incoming) không được chiếm cú bấm đã post native down"
            )
        }
        // Dragged/UP của chính drag đã forward vẫn đi native (không bị chặn bởi chính claim của nó).
        XCTAssertFalse(
            PressGestureExclusion.blocks(incoming: .drag, dragForwarded: true, comboConsumed: false, longHoldFired: false)
        )
    }

    // MARK: - I7: drift px trong cú click → chỉ 1 trigger

    /// I7: rung tay ≤ 9.99pt bị nuốt và cú bấm chỉ resolve **một** lần (replay), drag thì không replay.
    func testDriftBelowThresholdResolvesExactlyOnce() {
        let wobble = DriftScenario(distance: 3)
        XCTAssertEqual(wobble.route, .swallowed)
        XCTAssertEqual(wobble.replays, 1, "I7: drift 3pt → đúng 1 replay")
        XCTAssertEqual(wobble.nativeDragDowns, 0, "I7: drift dưới ngưỡng không được mở menu")

        let drag = DriftScenario(distance: 36)
        XCTAssertEqual(drag.route, .activatedNativeDown)
        XCTAssertEqual(drag.nativeDragDowns, 1, "I7: ≥10pt → post native down mở menu")
        XCTAssertEqual(drag.replays, 0, "I7: drag huỷ replay/single — không bao giờ menu + replay cùng một cú")
    }

    /// I7: biên ngưỡng — 9.99pt vẫn là click, 10.0pt đã là drag (không có vùng mơ hồ).
    func testDriftThresholdBoundary() {
        XCTAssertEqual(PressGestureExclusion.dragRoute(distance: 9.99, dragForwarded: false), .swallowed)
        XCTAssertEqual(PressGestureExclusion.dragRoute(distance: 10.0, dragForwarded: false), .activatedNativeDown)
        // Bounce (≤4pt) luôn nằm trong vùng bị nuốt.
        XCTAssertEqual(
            PressGestureExclusion.dragRoute(distance: TapMouseConstants.maximumBounceDistance, dragForwarded: false),
            .swallowed
        )
    }

    /// I6/I7: sau khi drag đã mở native, drift nhỏ (kể cả 0pt) vẫn đi native —
    /// không quay lại nuốt event của app/menu đang giữ nút.
    func testDriftGoesNativeAfterFirstClaim() {
        XCTAssertEqual(PressGestureExclusion.dragRoute(distance: 0, dragForwarded: true), .nativeForwarded)
        XCTAssertEqual(PressGestureExclusion.dragRoute(distance: 1, dragForwarded: true), .nativeForwarded)
        XCTAssertEqual(PressGestureExclusion.dragRoute(distance: 10, dragForwarded: true), .nativeForwarded)
        // Trước claim thì cùng khoảng cách đó lại bị nuốt.
        XCTAssertEqual(PressGestureExclusion.dragRoute(distance: 1, dragForwarded: false), .swallowed)
    }

    // MARK: - I8: UP bắt buộc là mouseUp tương ứng, chỉ một đích post

    /// I8: mapping nhả của mọi nút là mouse-UP (không bao giờ mouseDown) và đúng loại.
    func testSyntheticReleaseIsAlwaysTheMatchingMouseUp() {
        let expected: [MouseButton: CGEventType] = [
            .left: .leftMouseUp,
            .right: .rightMouseUp,
            .middle: .otherMouseUp,
            .button3: .otherMouseUp,
            .button4: .otherMouseUp
        ]
        for button in MouseButton.allCases {
            XCTAssertEqual(
                PressLedger.releaseEventType(for: button),
                expected[button],
                "I8: UP của \(button.displayName) phải là mouseUp tương ứng"
            )
            XCTAssertTrue(
                PressLedger.releaseEventType(for: button).rawValue == CGEventType.leftMouseUp.rawValue
                    || PressLedger.releaseEventType(for: button).rawValue == CGEventType.rightMouseUp.rawValue
                    || PressLedger.releaseEventType(for: button).rawValue == CGEventType.otherMouseUp.rawValue,
                "I8: cấm post mouseDown làm sự kiện nhả"
            )
        }
    }

    /// I8: replay/release chỉ post vào một đích duy nhất `.cgSessionEventTap`.
    func testSyntheticEventsHaveSinglePostTarget() {
        XCTAssertEqual(
            PressLedger.syntheticPostTarget.rawValue,
            CGEventTapLocation.cgSessionEventTap.rawValue,
            "I8: post thêm vào .cghidEventTap sẽ tạo double click/drag"
        )
    }

    // MARK: - I9: watchdog không nuốt drag active

    // I9: Primary hold watchdog timeout an toàn cho drag
    func testPrimaryHoldWatchdogTimeout() {
        XCTAssertEqual(TapMouseConstants.primaryHoldWatchdogTimeout, 4.0)
    }

    /// I9: drag đang mở → đo thời gian **im lặng**, không đo tổng thời gian giữ.
    func testWatchdogMeasuresSilenceWhileDragForwarded() {
        let timeout = TapMouseConstants.primaryHoldWatchdogTimeout
        // Giữ 100s nhưng vừa có hoạt động → không được đụng vào drag.
        XCTAssertEqual(
            PressGestureExclusion.watchdogVerdict(
                dragForwarded: true, silence: 0.5, heldDuration: 100, timeout: timeout
            ),
            .forwardDragContinuation,
            "I9: ngưng di chuyển không phải UP"
        )
        XCTAssertEqual(
            PressGestureExclusion.watchdogVerdict(
                dragForwarded: true, silence: timeout, heldDuration: 100, timeout: timeout
            ),
            .forwardDragContinuation,
            "Ngay tại ngưỡng vẫn chưa dọn"
        )
        XCTAssertEqual(
            PressGestureExclusion.watchdogVerdict(
                dragForwarded: true, silence: timeout + 0.1, heldDuration: 101, timeout: timeout
            ),
            .clearAndPostNativeUp,
            "I9: buộc clear drag session thì phải phát native UP"
        )
    }

    /// I9: chưa forward drag → dọn state không phát UP mồ côi (I12).
    func testWatchdogClearsWithoutNativeUpWhenNothingForwarded() {
        let timeout = TapMouseConstants.primaryHoldWatchdogTimeout
        XCTAssertEqual(
            PressGestureExclusion.watchdogVerdict(dragForwarded: false, silence: 0.1, heldDuration: 1, timeout: timeout),
            .keepWaiting
        )
        XCTAssertEqual(
            PressGestureExclusion.watchdogVerdict(
                dragForwarded: false, silence: timeout, heldDuration: timeout + 1, timeout: timeout
            ),
            .clearWithoutNativeUp
        )
    }

    // MARK: - I10: xả nút an toàn khi dừng/reset

    /// I10: chỉ nút app thực sự đang giữ DOWN mới cần synthetic UP (không phát mù).
    func testTeardownReleasesOnlyButtonsTheAppIsHolding() {
        var ledger = PressLedger()
        _ = ledger.resolve(.down, button: .left, fsmPasses: true)
        _ = ledger.resolve(.down, button: .right, fsmPasses: true)
        _ = ledger.resolve(.down, button: .button3, fsmPasses: false) // bị nuốt → app không giữ

        XCTAssertEqual(ledger.buttonsHoldingDown, [.left, .right])

        let plan = ReleaseOnTeardown(ledger: ledger, deferredReplayUpCount: 2)
        XCTAssertEqual(plan.buttonsToRelease, [.left, .right], "I10: không phát UP cho nút chưa từng bị giữ")
        XCTAssertTrue(plan.flushesDeferredReplayUps, "I10: replay UP đang hoãn phải flush đồng bộ")
        XCTAssertFalse(plan.isNoop)
    }

    /// I10: không giữ nút nào và không replay nào đang hoãn → không spam reset.
    func testTeardownIsNoopWhenNothingHeld() {
        let plan = ReleaseOnTeardown(ledger: PressLedger(), deferredReplayUpCount: 0)
        XCTAssertTrue(plan.buttonsToRelease.isEmpty)
        XCTAssertFalse(plan.flushesDeferredReplayUps)
        XCTAssertTrue(plan.isNoop)
    }

    /// I10: sau khi phát UP, nút không còn trong danh sách phải xả (không xả lặp).
    func testTeardownPlanShrinksAfterRelease() {
        var ledger = PressLedger()
        _ = ledger.resolve(.down, button: .middle, fsmPasses: true)
        XCTAssertEqual(ReleaseOnTeardown(ledger: ledger, deferredReplayUpCount: 0).buttonsToRelease, [.middle])

        _ = ledger.resolve(.up, button: .middle, fsmPasses: true)
        XCTAssertTrue(ReleaseOnTeardown(ledger: ledger, deferredReplayUpCount: 0).isNoop)
    }

    // MARK: - I11: bounce filter chỉ áp dụng cho nút TapMouse đang quản lý

    /// I11: nút không có session và recognizer không xử lý → không ghi mốc bounce.
    func testBounceMarkerOnlyTrackedForManagedButtons() {
        XCTAssertFalse(
            PressGestureExclusion.tracksBounceMarker(hasSession: false, recognizerHandles: false),
            "I11: nút không quản lý phải pass-through — ghi UP rồi suppress DOWN sẽ nuốt UP của drag"
        )
        XCTAssertTrue(PressGestureExclusion.tracksBounceMarker(hasSession: true, recognizerHandles: false))
        XCTAssertTrue(PressGestureExclusion.tracksBounceMarker(hasSession: false, recognizerHandles: true))
        XCTAssertTrue(PressGestureExclusion.tracksBounceMarker(hasSession: true, recognizerHandles: true))
    }

    /// I11: khi không có mốc UP (nút không quản lý) thì DOWN không bao giờ bị coi là nhiễu.
    func testUnmanagedButtonNeverBounceSuppressed() {
        let tracked = PressGestureExclusion.tracksBounceMarker(hasSession: false, recognizerHandles: false)
        XCTAssertFalse(tracked)
        // Không có mốc → không có quyết định bounce nào được tạo ra.
        XCTAssertFalse(
            tracked && PressGestureExclusion.isBounceDown(
                sinceLastUp: 0.001, distance: 0, minimumDoubleClickInterval: 0.08, maximumBounceDistance: 4
            )
        )
    }
}

// MARK: - Helpers

/// Mô phỏng tối thiểu nhánh replay (Core, không CGEvent): DOWN post ngay, UP post sau `postUpDelay`.
/// Dùng `ManualScheduler` để không có sleep nào trong test.
private final class ReplaySimulator {
    let scheduler = ManualScheduler()
    private(set) var downs = 0
    private(set) var ups = 0

    func post(plan: PressGestureExclusion.NativeClickReplayPlan = .init()) {
        downs += 1
        scheduler.schedule(after: plan.postUpDelay) { [weak self] in
            self?.ups += 1
        }
    }
}

/// Một cú bấm có drift: hoặc bị nuốt rồi replay đúng một lần, hoặc thành drag native (không replay).
private struct DriftScenario {
    let route: PressGestureExclusion.DragRoute
    let replays: Int
    let nativeDragDowns: Int

    init(distance: Double) {
        let route = PressGestureExclusion.dragRoute(distance: distance, dragForwarded: false)
        self.route = route
        switch route {
        case .swallowed:
            // Cú bấm resolve đúng một lần bằng replay native (I2/I7).
            let simulator = ReplaySimulator()
            simulator.post()
            simulator.scheduler.advance(by: TapMouseConstants.nativeClickUpSplitDelay)
            replays = simulator.downs == 1 && simulator.ups == 1 ? 1 : 0
            nativeDragDowns = 0
        case .activatedNativeDown, .nativeForwarded:
            // Drag mở menu → replay/single bị huỷ (I7: không bao giờ menu + replay cùng một cú).
            replays = 0
            nativeDragDowns = 1
        }
    }
}
