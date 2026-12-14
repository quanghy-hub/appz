import Foundation
@testable import TapMouseCore
import XCTest

/// Model-based / property test có seed cố định cho FSM Core (STATE_MACHINE.md I1–I12).
///
/// Sinh 10.000 chuỗi input ngẫu nhiên nhưng **hợp lệ về mặt vật lý** (down/up/drag/hold/scroll/
/// secondary/reset), chạy `MappingEngine` + `PressLedger` + các cổng `PressGestureExclusion`, rồi so
/// với một reference model nhỏ. Bất biến được assert:
/// - **no stuck buttons**: hết chuỗi (sau khi nhả hết) engine không còn primary/consumed, app không
///   còn giữ nút nào, ledger không còn cú bấm mở;
/// - **no double fire**: giữ nút phụ rồi DOWN lặp không bắn action lần hai; mỗi event tối đa 1 action;
/// - **no lost release**: UP của nút đã bị chiếm DOWN vẫn bị chiếm; UP không bị nuốt khi app đang giữ
///   nút, không UP mồ côi khi ledger biết cú bấm (I10/I12) — và không ép gì khi ledger không biết DOWN;
/// - **no action after expiry**: sau `staleStateTimeout` không còn action/replay nào (I6);
/// - **một cú = một kết quả**: drag / combo / longHold không thể cùng chiếm một cú bấm (I1), và cú bấm
///   đã bị chiếm thì kết thúc bằng `closeWithoutClick`, không click/replay (I5/I7);
/// - **I2/I4/I9/I11**: replay không bao giờ atomic, watchdog không cắt drag đang sống, bounce chỉ áp
///   cho nút được quản lý và đúng cửa sổ.
///
/// Không có `sleep`: thời gian chỉ trôi qua `MutableTestClock` + `ManualScheduler`.
final class FSMPropertyTests: XCTestCase {
    private static let sequenceCount = 10000
    private static let seed: UInt64 = 0x5EED_1A2B_3C4D_5E6F

    func testMappingEngineMatchesReferenceModelOverRandomSequences() {
        let property = EngineModelPropertyTest(sequenceCount: Self.sequenceCount, seed: Self.seed)
        property.run()
        XCTAssertTrue(property.failures.isEmpty, property.failureReport)
    }

    func testReplayWatchdogAndBounceGatesHoldOnRandomInput() {
        let property = GatePropertyTest(sequenceCount: Self.sequenceCount, seed: Self.seed &* 31)
        property.run()
        XCTAssertTrue(property.failures.isEmpty, property.failureReport)
    }
}

// MARK: - Engine vs reference model

/// Chạy N chuỗi ngẫu nhiên (seed tất định) và gom mọi vi phạm bất biến.
private final class EngineModelPropertyTest {
    private let env = PropertyEnvironment()
    private let sequenceCount: Int
    private let seed: UInt64
    private(set) var failures: [String] = []

    init(sequenceCount: Int, seed: UInt64) {
        self.sequenceCount = sequenceCount
        self.seed = seed
    }

    var failureReport: String {
        failures.prefix(3).joined(separator: "\n")
    }

    func run() {
        for index in 0 ..< sequenceCount {
            var sequence = SequenceRun(env: env, index: index, seed: seed &+ UInt64(index))
            sequence.run()
            guard sequence.failures.isEmpty else {
                failures = sequence.failures
                return
            }
        }
    }
}

/// Một chuỗi input: engine + model + ledger + app delivery + claim của cú bấm hiện tại.
private struct SequenceRun {
    let env: PropertyEnvironment
    let index: Int
    private var rng: SplitMix64
    private let clock = MutableTestClock()
    private let engine: MappingEngine
    private var model: ReferenceModel
    private var ledger = PressLedger()
    private var app = AppDelivery()
    private var claims = PressClaims()
    private var elapsed: TimeInterval = 0
    private var physicalHeld: Set<MouseButton> = []
    private var events: [String] = []
    private(set) var failures: [String] = []

    init(env: PropertyEnvironment, index: Int, seed: UInt64) {
        self.env = env
        self.index = index
        rng = SplitMix64(seed: seed)
        engine = MappingEngine(
            clock: clock,
            timeouts: MappingEngineTimeouts(staleStateTimeout: env.staleTimeout)
        )
        model = ReferenceModel(config: env.modelConfig)
    }

    mutating func run() {
        for _ in 0 ..< Int.random(in: 8 ... 18, using: &rng) {
            let op = InputOp.random(using: &rng, env: env, physicalHeld: physicalHeld)
            events.append(op.description)
            trackPhysicalHold(op)
            apply(op)
            assertInvariants()
            guard failures.isEmpty else { return }
        }
        checkExpiry()
        closeOut()
    }

    // MARK: Applying input

    private mutating func trackPhysicalHold(_ op: InputOp) {
        switch op {
        case let .buttonDown(button):
            physicalHeld.insert(button)
        case let .buttonUp(button):
            physicalHeld.remove(button)
        case .reset:
            physicalHeld.removeAll()
        default:
            break
        }
    }

    private mutating func apply(_ op: InputOp) {
        switch op {
        case let .hold(delta):
            clock.advance(by: delta)
            elapsed += delta
            // Engine expire khi bị *đọc* (getter/handle); không có event nào nên model trôi theo.
            model.expire(now: now)
        case .reset:
            engine.reset()
            model.reset()
            ledger.reset()
            app.reset()
            claims.reset()
        case let .drag(distance):
            applyDrag(distance: distance)
        case .longHoldFire:
            claims.claimLongHold()
        case let .buttonDown(button):
            applyButtonDown(button)
        case let .buttonUp(button):
            applyButtonUp(button)
        case let .scroll(direction):
            applyScroll(direction)
        }
    }

    private mutating func applyDrag(distance: Double) {
        let route = PressGestureExclusion.dragRoute(distance: distance, dragForwarded: claims.dragForwarded)
        var dragPasses = false
        switch route {
        case .swallowed:
            // I3/I7: dưới 10pt → nuốt event, cú bấm chưa resolve gì (chờ UP).
            break
        case .activatedNativeDown:
            // I6/I7: post native down (nếu gesture khác chưa chiếm), huỷ replay của cú này.
            dragPasses = claims.claimDrag()
            if dragPasses {
                ledger.recordSynthetic(.down, button: env.primary)
                if let failure = app.recordSyntheticDown(env.primary) {
                    fail(failure)
                }
            }
        case .nativeForwarded:
            // I6: đã native → đi native, không kiểm lại ngưỡng, không post đúp.
            dragPasses = true
        }
        check(claims.dragNativeDowns <= 1, "I6: drag native down post 2 lần")
        if let failure = app.apply(&ledger, phase: .dragged, button: env.primary, fsmPasses: dragPasses) {
            fail(failure)
        }
    }

    private mutating func applyButtonDown(_ button: MouseButton) {
        let decision = engine.handle(.buttonDown(button), settings: env.settings)
        let expected = model.buttonDown(button, now: now)
        compare(decision, expected, step: .buttonDown(button))

        if button == env.primary {
            claims.reset()
        } else if decision.consumesButtonAction {
            let claimed = claims.claimCombo()
            if case .executeAction = decision, claimed {
                model.deliveredExecutions += 1
            }
        }

        // App-level: DOWN của primary hold-combo luôn bị session nuốt (`routeButtonEvent`),
        // kể cả khi engine trả passThrough → dùng đúng quyết định đó cho ledger.
        let passes = button != env.primary && !decision.shouldBlockOriginalInput
        if let failure = app.apply(&ledger, phase: .down, button: button, fsmPasses: passes) {
            fail(failure)
        }
    }

    private mutating func applyButtonUp(_ button: MouseButton) {
        let decision = engine.handle(.buttonUp(button), settings: env.settings)
        let expected = model.buttonUp(button, now: now)
        compare(decision, expected, step: .buttonUp(button))

        // UP của primary cũng bị session xử lý (replay/action) → không đi native.
        let passes = button != env.primary && !decision.shouldBlockOriginalInput
        if let failure = app.apply(&ledger, phase: .up, button: button, fsmPasses: passes) {
            fail(failure)
        }
        check(!ledger.buttonsHoldingDown.contains(button), "no stuck: UP xong vẫn còn giữ \(button)")
        guard button == env.primary else { return }
        checkPressEnd()
        claims.reset()
    }

    /// I1/I5/I7: cú bấm đã bị chiếm thì nhả không click/replay; Long Hold đã chạy → không replay.
    private mutating func checkPressEnd() {
        if claims.longHoldFired {
            check(
                PressGestureExclusion.resolutionAfterHoldUp(longHoldFired: true) == .closeWithoutReplay,
                "I5: long hold đã chạy → nhả không replay"
            )
        }
        let expected: PressGestureExclusion.PressEndResolution = claims.hasClaim ? .closeWithoutClick : .resolveClick
        let actual = PressGestureExclusion.resolutionAtPressEnd(
            dragForwarded: claims.dragForwarded,
            comboConsumed: claims.comboConsumed,
            longHoldFired: claims.longHoldFired
        )
        check(
            actual == expected,
            "I1/I7: kết thúc cú bấm sai (drag=\(claims.dragForwarded) combo=\(claims.comboConsumed) lh=\(claims.longHoldFired))"
        )
    }

    private mutating func applyScroll(_ direction: ScrollDirection) {
        let decision = engine.handle(.scroll(direction), settings: env.settings)
        let expected = model.scroll(direction, now: now)
        compare(decision, expected, step: .scroll(direction))
        if decision.consumesButtonAction {
            let claimed = claims.claimCombo()
            if case .executeAction = decision, claimed {
                model.deliveredExecutions += 1
            }
        }
    }

    // MARK: Invariants

    private mutating func assertInvariants() {
        checkPrimaryAndCounts()
        checkClaims()
        let maxTrackedState = 1 + MouseButton.allCases.count + ScrollDirection.allCases.count * 2
        check(
            engine.trackedStateCount <= maxTrackedState,
            "state phình: \(engine.trackedStateCount) > \(maxTrackedState)"
        )
    }

    private mutating func checkPrimaryAndCounts() {
        let expectedPrimary = model.primaryActive ? env.primary : nil
        let actualPrimary = engine.activePrimaryButton
        check(
            actualPrimary == expectedPrimary,
            "stuck/expire: primary \(String(describing: actualPrimary)) != \(String(describing: expectedPrimary))"
        )
        check(
            engine.executedActions.count == min(model.engineExecutions, 64),
            "double fire/lost action: engine \(engine.executedActions.count) != model \(model.engineExecutions)"
        )
        check(
            model.deliveredExecutions <= model.engineExecutions,
            "một cú nhiều kết quả: delivered \(model.deliveredExecutions) > engine \(model.engineExecutions)"
        )
    }

    private mutating func checkClaims() {
        check(!(claims.dragForwarded && claims.longHoldFired), "I1: drag và longHold cùng chiếm một cú")
        check(
            !(claims.comboConsumed && (claims.dragForwarded || claims.longHoldFired)),
            "I1: combo chiếm cùng drag/longHold"
        )
    }

    /// I6: mất UP → expire; không action nào được chạy sau đó.
    private mutating func checkExpiry() {
        clock.advance(by: env.staleTimeout + 1)
        elapsed += env.staleTimeout + 1
        let executionsBeforeExpiry = engine.executedActions.count
        _ = engine.handle(.scroll(.up), settings: env.settings)
        _ = model.scroll(.up, now: now)
        _ = engine.handle(.buttonDown(.right), settings: env.settings)
        _ = model.buttonDown(.right, now: now)
        check(engine.activePrimaryButton == nil, "no action after expiry: primary sống lại")
        check(
            engine.executedActions.count == executionsBeforeExpiry,
            "no action after expiry: vẫn chạy action mới"
        )
    }

    /// Nhả hết rồi khẳng định không có gì bị kẹt (no stuck / no lost release).
    private mutating func closeOut() {
        for button in MouseButton.allCases {
            _ = engine.handle(.buttonUp(button), settings: env.settings)
            _ = app.apply(&ledger, phase: .up, button: button, fsmPasses: true)
        }
        check(engine.activePrimaryButton == nil, "no stuck: primary còn giữ sau khi nhả")
        check(engine.trackedStateCount == 0, "no stuck: state còn \(engine.trackedStateCount) sau khi nhả")
        check(ledger.openPresses.isEmpty, "no lost release: \(ledger.openPresses) vẫn mở")
        check(app.holds.isEmpty, "no stuck: app còn giữ nút \(app.holds) sau khi nhả hết")
    }

    // MARK: Helpers

    private var now: TimeInterval {
        PropertyEnvironment.timeBase + elapsed
    }

    private mutating func compare(_ actual: MappingDecision, _ expected: MappingDecision, step: InputOp) {
        guard actual != expected else { return }
        fail("\(step): engine=\(actual) model=\(expected)")
    }

    /// Nhận `String` đã evaluate thay vì @autoclosure: message thường đọc `engine`/`claims`/`app`
    /// trong khi `check` là mutating, và autoclosure trì hoãn đọc gây exclusivity violation.
    private mutating func check(_ condition: Bool, _ message: String) {
        guard !condition else { return }
        fail(message)
    }

    private mutating func fail(_ message: String) {
        let suffix = events.isEmpty ? "" : " | \(events.suffix(8).joined(separator: " → "))"
        failures.append("seq #\(index) \(message)\(suffix)")
    }
}

// MARK: - Replay / watchdog / bounce gates

/// I2, I4, I9, I11 trên chuỗi ngẫu nhiên: replay không atomic, watchdog không cắt drag đang sống,
/// bounce chỉ áp cho nút quản lý và đúng cửa sổ.
private final class GatePropertyTest {
    private let sequenceCount: Int
    private let seed: UInt64
    private(set) var failures: [String] = []

    init(sequenceCount: Int, seed: UInt64) {
        self.sequenceCount = sequenceCount
        self.seed = seed
    }

    var failureReport: String {
        failures.prefix(3).joined(separator: "\n")
    }

    func run() {
        for index in 0 ..< sequenceCount {
            var rng = SplitMix64(seed: seed &+ UInt64(index))
            runOne(&rng, index: index)
            guard failures.isEmpty else { return }
        }
    }

    private func runOne(_ rng: inout SplitMix64, index: Int) {
        checkReplayIsSplit(rng: &rng, index: index)
        checkWatchdogKeepsLiveDrag(rng: &rng, index: index)
        checkBounceNeedsManagedButton(rng: &rng, index: index)
        checkBounceWindowAndArea(rng: &rng, index: index)
    }

    /// I2: mọi cấu hình delay (kể cả 0/âm) đều thành hai lượt post, không bao giờ atomic.
    private func checkReplayIsSplit(rng: inout SplitMix64, index: Int) {
        let delay = Double.random(in: -0.1 ... 0.2, using: &rng)
        let plan = PressGestureExclusion.NativeClickReplayPlan(upSplitDelay: delay)
        let scheduler = ManualScheduler()
        var ups = 0
        scheduler.schedule(after: plan.postUpDelay) { ups += 1 }
        check(ups == 0, "I2: UP post cùng batch với DOWN (delay=\(delay))", index)
        scheduler.advance(by: plan.postUpDelay)
        check(ups == 1, "I2: replay phải đúng 1 UP (delay=\(delay))", index)
        check(scheduler.pendingCount == 0, "I2: UP còn treo sau khi tới hạn", index)
    }

    /// I9: drag đang mở + vừa có hoạt động → watchdog không được clear, dù đã giữ rất lâu.
    private func checkWatchdogKeepsLiveDrag(rng: inout SplitMix64, index: Int) {
        let silence = Double.random(in: 0 ... 3.9, using: &rng)
        let held = Double.random(in: 0 ... 1000, using: &rng)
        let verdict = PressGestureExclusion.watchdogVerdict(
            dragForwarded: true,
            silence: silence,
            heldDuration: held
        )
        check(verdict != .clearAndPostNativeUp, "I9: watchdog cắt drag đang sống (silence=\(silence))", index)
    }

    /// I11: nút không quản lý → không có mốc bounce → không bao giờ bị suppress.
    private func checkBounceNeedsManagedButton(rng _: inout SplitMix64, index: Int) {
        let managed = PressGestureExclusion.tracksBounceMarker(hasSession: false, recognizerHandles: false)
        check(!managed, "I11: nút không quản lý không được ghi mốc bounce", index)
    }

    /// I4: bounce chỉ khi window + vùng bật và thời gian/khoảng cách còn trong ngưỡng.
    private func checkBounceWindowAndArea(rng: inout SplitMix64, index: Int) {
        let window = Double.random(in: 0 ... 0.1, using: &rng)
        let distance = Double.random(in: 0 ... 6, using: &rng)
        let since = Double.random(in: 0 ... 0.1, using: &rng)
        let bounce = PressGestureExclusion.isBounceDown(
            sinceLastUp: since,
            distance: distance,
            minimumDoubleClickInterval: window,
            maximumBounceDistance: TapMouseConstants.maximumBounceDistance
        )
        let withinWindowAndArea = window > 0 && since < window && distance <= TapMouseConstants.maximumBounceDistance
        check(
            !bounce || withinWindowAndArea,
            "I4: bounce vượt cửa sổ/vùng (window=\(window) since=\(since) distance=\(distance))",
            index
        )
    }

    private func check(_ condition: Bool, _ message: @autoclosure () -> String, _ index: Int) {
        guard !condition else { return }
        failures.append("seq #\(index) \(message())")
    }
}

// MARK: - Environment

/// Cấu hình dùng chung (một chỗ duy nhất để đổi combo/scroll/thời gian của property test).
private struct PropertyEnvironment {
    /// `MutableTestClock` bắt đầu ở `Date(timeIntervalSince1970: 1000)`; model dùng cùng mốc để
    /// phép trừ thời gian trùng bit với engine (tránh lệch số học ở biên repeat interval).
    static let timeBase: TimeInterval = 1000

    let primary: MouseButton
    let generatedSecondaries: [MouseButton]
    let mappedSecondaries: Set<MouseButton>
    let mappedScrolls: Set<ScrollDirection>
    let action: UserAction
    let blockOriginal: Bool
    let staleTimeout: TimeInterval
    let scrollThreshold: Int
    let scrollRepeatInterval: TimeInterval
    let settings: HoldComboSettings

    init() {
        let primaryButton = MouseButton.button3
        let comboAction = UserAction.catalogAction(actionId: "property_action")
        let threshold = 2
        let repeatIntervalMS = 50

        primary = primaryButton
        generatedSecondaries = [.right, .middle, .button4]
        mappedSecondaries = [.right, .middle]
        mappedScrolls = [.up]
        action = comboAction
        blockOriginal = true
        staleTimeout = 30
        scrollThreshold = threshold
        scrollRepeatInterval = Double(repeatIntervalMS) / 1000
        settings = Self.makeSettings(
            primary: primaryButton,
            action: comboAction,
            threshold: threshold,
            repeatIntervalMS: repeatIntervalMS
        )
    }

    var modelConfig: ReferenceModel.Config {
        ReferenceModel.Config(
            primary: primary,
            staleTimeout: staleTimeout,
            scrollThreshold: scrollThreshold,
            scrollRepeatInterval: scrollRepeatInterval,
            blockOriginal: blockOriginal,
            mappedSecondaries: mappedSecondaries,
            mappedScrolls: mappedScrolls,
            action: action
        )
    }

    /// Layer của mọi nút phụ phải TẮT tường minh: `HoldComboSettings` normalization bật mặc định layer
    /// của .button4 — bật nhầm sẽ promote nút phụ thành primary và phá model.
    private static func makeSettings(
        primary: MouseButton,
        action: UserAction,
        threshold: Int,
        repeatIntervalMS: Int
    ) -> HoldComboSettings {
        let layers = MouseButton.allCases.map { button in
            HoldLayer(
                primaryButton: button,
                enabled: button == primary,
                secondaryMappings: button == primary
                    ? [
                        SecondaryMapping(secondary: .button(.right), enabled: true, action: action),
                        SecondaryMapping(secondary: .button(.middle), enabled: true, action: action),
                        SecondaryMapping(secondary: .scroll(.up), enabled: true, action: action)
                    ]
                    : []
            )
        }
        return HoldComboSettings(
            layers: layers,
            blockOriginalSecondaryInput: true,
            timing: HoldComboTiming(scrollStepThreshold: threshold, scrollRepeatIntervalMS: repeatIntervalMS)
        )
    }
}

// MARK: - Claims (I1/I6/I7)

/// Claim của một cú bấm: drag / combo / longHold loại trừ nhau qua `PressGestureExclusion.blocks`.
private struct PressClaims {
    private(set) var dragForwarded = false
    private(set) var longHoldFired = false
    private(set) var comboConsumed = false
    private(set) var dragNativeDowns = 0

    var hasClaim: Bool {
        dragForwarded || comboConsumed || longHoldFired
    }

    mutating func claimDrag() -> Bool {
        guard !blocks(.drag) else { return false }
        dragNativeDowns += 1
        dragForwarded = true
        return true
    }

    mutating func claimLongHold() {
        guard !blocks(.longHold) else { return }
        longHoldFired = true
    }

    mutating func claimCombo() -> Bool {
        guard !blocks(.combo) else { return false }
        comboConsumed = true
        return true
    }

    mutating func reset() {
        dragForwarded = false
        longHoldFired = false
        comboConsumed = false
        dragNativeDowns = 0
    }

    private func blocks(_ incoming: PressGestureExclusion.Incoming) -> Bool {
        PressGestureExclusion.blocks(
            incoming: incoming,
            dragForwarded: dragForwarded,
            comboConsumed: comboConsumed,
            longHoldFired: longHoldFired
        )
    }
}

// MARK: - App-side delivery (I8/I12)

/// Đối chiếu chuỗi sự kiện app **thật sự** nhận sau khi `PressLedger` phán quyết: không hai DOWN liên
/// tiếp không UP (I8), không UP bị nuốt khi app đang giữ nút (I12), và không ép gì khi ledger không
/// biết cú bấm (tap tắt/mất quyền/reset → I12 "không ép").
private struct AppDelivery {
    private(set) var holds: Set<MouseButton> = []

    mutating func reset() {
        holds.removeAll()
    }

    /// TapMouse tự post DOWN (drag native/replay) → app thật sự nhận DOWN.
    /// I8: hai DOWN liên tiếp không kèm UP là lỗi dính chuột, phải không bao giờ xảy ra.
    mutating func recordSyntheticDown(_ button: MouseButton) -> String? {
        guard !holds.contains(button) else {
            return "I8: post DOWN thứ hai cho \(button) khi app còn đang giữ (thiếu UP)"
        }
        holds.insert(button)
        return nil
    }

    mutating func apply(
        _ ledger: inout PressLedger,
        phase: PressLedger.Phase,
        button: MouseButton,
        fsmPasses: Bool
    ) -> String? {
        let known = ledger.openPresses.contains(button)
        let verdict = ledger.resolve(phase, button: button, fsmPasses: fsmPasses)
        if !known, verdict != .keep {
            return "I12: ép \(phase) cho \(button) dù ledger không biết cú bấm"
        }

        var passes = fsmPasses
        switch verdict {
        case .keep:
            break
        case .forcePass:
            passes = true
        case .forceSwallow:
            passes = false
        }
        return deliver(phase: phase, button: button, passes: passes, known: known)
    }

    private mutating func deliver(
        phase: PressLedger.Phase,
        button: MouseButton,
        passes: Bool,
        known: Bool
    ) -> String? {
        switch phase {
        case .down where passes:
            guard !holds.contains(button) else {
                return "I8: DOWN thứ hai khi app đang giữ \(button) (giữa hai DOWN không có UP)"
            }
            holds.insert(button)
        case .dragged where passes:
            guard holds.contains(button) else {
                return "I12: dragged tới app trong khi app không giữ \(button)"
            }
        case .up:
            if passes {
                // UP mồ côi chỉ hợp lệ khi TapMouse không biết DOWN (I12: không ép).
                guard holds.contains(button) || !known else {
                    return "I8: UP mồ côi cho \(button) dù ledger biết cú bấm"
                }
            } else {
                guard !holds.contains(button) else {
                    return "I12: UP bị nuốt trong khi app đang giữ \(button) (lost release)"
                }
            }
            holds.remove(button)
        default:
            break
        }
        return nil
    }
}

// MARK: - Input ops

private enum InputOp: CustomStringConvertible {
    case buttonDown(MouseButton)
    case buttonUp(MouseButton)
    case drag(distance: Double)
    case longHoldFire
    case scroll(ScrollDirection)
    case hold(TimeInterval)
    case reset

    var description: String {
        switch self {
        case let .buttonDown(button):
            "down(\(button.displayName))"
        case let .buttonUp(button):
            "up(\(button.displayName))"
        case let .drag(distance):
            "drag(\(Int(distance))pt)"
        case .longHoldFire:
            "longHold"
        case let .scroll(direction):
            "scroll(\(direction.displayName))"
        case let .hold(delta):
            "hold(\(String(format: "%.2f", delta))s)"
        case .reset:
            "reset"
        }
    }

    /// Sinh chuỗi **vật lý hợp lệ**: không DOWN hai lần cho nút đang giữ (phần cứng không làm vậy;
    /// trường hợp mất UP được test riêng bằng `.hold` quá `staleTimeout`).
    static func random(using rng: inout SplitMix64, env: PropertyEnvironment, physicalHeld: Set<MouseButton>) -> InputOp {
        var candidates: [InputOp] = []
        if physicalHeld.contains(env.primary) {
            candidates += [
                .buttonUp(env.primary),
                .buttonUp(env.primary),
                .drag(distance: Double.random(in: 0 ... 40, using: &rng)),
                .drag(distance: Double.random(in: 0 ... 40, using: &rng)),
                .longHoldFire,
                .scroll(randomScroll(using: &rng)),
                .hold(randomHold(using: &rng))
            ]
        } else {
            candidates += [.buttonDown(env.primary), .buttonDown(env.primary)]
        }
        for button in env.generatedSecondaries {
            candidates.append(physicalHeld.contains(button) ? .buttonUp(button) : .buttonDown(button))
        }
        candidates += [.scroll(randomScroll(using: &rng)), .hold(0.03), .hold(0.07), .reset]
        return candidates.randomElement(using: &rng) ?? .reset
    }

    private static func randomScroll(using rng: inout SplitMix64) -> ScrollDirection {
        Bool.random(using: &rng) ? .up : .down
    }

    /// Đôi khi trôi qua ngưỡng stale (mất UP); giá trị không trùng biên repeat interval.
    private static func randomHold(using rng: inout SplitMix64) -> TimeInterval {
        Bool.random(using: &rng) ? 0.03 : Double.random(in: 31 ... 45, using: &rng)
    }
}

/// PRNG có seed để test hoàn toàn deterministic (không phụ thuộc `SystemRandomNumberGenerator`).
private struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
