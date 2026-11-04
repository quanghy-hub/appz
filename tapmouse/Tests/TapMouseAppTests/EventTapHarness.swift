import CoreGraphics
import Foundation
import TapMouseCore
import XCTest

// MARK: - Shared harness for EventTapController integration tests

/// Captures all CGEvents posted by the controller without touching the system.
final class CapturingEventPoster {
    var posted: [CGEvent] = []

    func post(_ event: CGEvent) {
        posted.append(event)
    }

    var types: [CGEventType] {
        posted.map(\.type)
    }

    func reset() {
        posted.removeAll()
    }
}

/// ActionRunner stub: records actions run, no real side effects.
final class ETStubActionRunner: ActionRunner {
    var ran: [UserAction] = []

    override func run(_ action: UserAction) {
        ran.append(action)
    }
}

// MARK: - Factory helpers

/// HoldComboSettings với nút primary được bật (cho hold-combo path).
func makeHoldSettings(
    button: MouseButton = .right,
    enabled: Bool = true,
    tapActionDelayMS: Int = 250
) -> HoldComboSettings {
    var layers = HoldComboSettings.defaultLayers
    if let idx = layers.firstIndex(where: { $0.primaryButton == button }) {
        layers[idx] = HoldLayer(primaryButton: button, enabled: enabled)
    }
    var timing = HoldComboTiming()
    timing.tapActionDelayMS = tapActionDelayMS
    return HoldComboSettings(layers: layers, timing: timing)
}

/// HoldComboSettings với nút primary được bật + 1 secondary scroll mapping.
func makeHoldSettingsWithScrollCombo(
    primaryButton: MouseButton = .right,
    tapActionDelayMS: Int = 250
) -> HoldComboSettings {
    var settings = makeHoldSettings(button: primaryButton, enabled: true, tapActionDelayMS: tapActionDelayMS)
    if let idx = settings.layers.firstIndex(where: { $0.primaryButton == primaryButton }) {
        let scrollUp = SecondaryMapping(
            secondary: .scroll(.up),
            enabled: true,
            action: .catalogAction(actionId: "scroll_up")
        )
        settings.layers[idx].secondaryMappings = [scrollUp]
    }
    return settings
}

/// ButtonActionSettings cho nút cho trước.
func makeButtonSettings(
    button: MouseButton = .right,
    singleEnabled: Bool = false,
    singleAction: UserAction? = nil,
    doubleEnabled: Bool = false,
    doubleAction: UserAction? = nil,
    longHoldEnabled: Bool = false,
    longHoldAction: UserAction? = nil,
    doubleClickWindowMS: Int = 300,
    minimumDoubleClickIntervalMS: Int = 0,
    longHoldDelayMS: Int = 500
) -> ButtonActionSettings {
    var settings = ButtonActionSettings()
    if singleEnabled {
        settings.upsertMapping(button: button, trigger: .singleClick, enabled: true, action: singleAction ?? .noAction)
    }
    if doubleEnabled {
        settings.upsertMapping(button: button, trigger: .doubleClick, enabled: true, action: doubleAction ?? .noAction)
    }
    if longHoldEnabled {
        settings.upsertMapping(button: button, trigger: .longHold, enabled: true, action: longHoldAction ?? .noAction)
    }
    let timing = ButtonActionTiming(
        doubleClickWindowMS: doubleClickWindowMS,
        minimumDoubleClickIntervalMS: minimumDoubleClickIntervalMS,
        longHoldDelayMS: longHoldDelayMS
    )
    return ButtonActionSettings(profiles: settings.profiles, timing: timing)
}

/// Tạo EventTapController với ManualScheduler và CapturingEventPoster.
func makeController(
    holdSettings: HoldComboSettings = HoldComboSettings.default,
    buttonSettings: ButtonActionSettings = ButtonActionSettings.default,
    scrollSettings: MouseScrollSettings = MouseScrollSettings.default,
    sessionScheduler: ManualScheduler,
    replayScheduler: ManualScheduler? = nil,
    trustProvider: @escaping () -> Bool = { true },
    poster: CapturingEventPoster,
    runner: ETStubActionRunner = ETStubActionRunner()
) -> EventTapController {
    let engine = MappingEngine()
    let ctrl = EventTapController(
        holdComboSettings: holdSettings,
        buttonActionSettings: buttonSettings,
        mouseScrollSettings: scrollSettings,
        mappingEngine: engine,
        actionRunner: runner,
        trustCacheScheduler: sessionScheduler,
        replayScheduler: replayScheduler ?? sessionScheduler,
        sessionScheduler: sessionScheduler
    )
    let cache = AccessibilityTrustCache(
        scheduler: sessionScheduler,
        provider: trustProvider
    )
    cache.refresh() // Khởi tạo isGranted ngay (không cần gọi start() trong test)
    ctrl.trustCache = cache
    ctrl.eventPoster = poster.post
    return ctrl
}

// MARK: - Synthetic CGEvent factories

func makeMouseDown(_ type: CGEventType, at pt: CGPoint = CGPoint(x: 100, y: 100), buttonNum: Int = 0) -> CGEvent? {
    let btn: CGMouseButton = (type == .leftMouseDown) ? .left : (type == .rightMouseDown ? .right : .center)
    let ev = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: pt, mouseButton: btn)
    if buttonNum > 0 {
        ev?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(buttonNum))
    }
    return ev
}

func makeMouseUp(_ type: CGEventType, at pt: CGPoint = CGPoint(x: 100, y: 100), buttonNum: Int = 0) -> CGEvent? {
    let btn: CGMouseButton = (type == .leftMouseUp) ? .left : (type == .rightMouseUp ? .right : .center)
    let ev = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: pt, mouseButton: btn)
    if buttonNum > 0 {
        ev?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(buttonNum))
    }
    return ev
}

func makeMouseDrag(_ type: CGEventType, at pt: CGPoint, buttonNum: Int = 0) -> CGEvent? {
    // A7: dẩn xuất button từ event type như makeMouseDown để tránh hard-code .left.
    let btn: CGMouseButton = switch type {
    case .leftMouseDragged:
        .left
    case .rightMouseDragged:
        .right
    default:
        .center
    }
    let ev = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: pt, mouseButton: btn)
    if buttonNum > 0 {
        ev?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(buttonNum))
    }
    return ev
}

/// Scroll event rời rạc với delta trên trục Y (discrete = không có phase/momentum/continuous).
func makeDiscreteScroll(deltaY: Int32) -> CGEvent? {
    let ev = CGEvent(
        scrollWheelEvent2Source: nil,
        units: .line,
        wheelCount: 1,
        wheel1: deltaY,
        wheel2: 0,
        wheel3: 0
    )
    // Đảm bảo discrete: phase=0, momentum=0, continuous=0
    ev?.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
    ev?.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
    ev?.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
    return ev
}

// MARK: - Main queue drain (harness helpers)

func etDrainMainQueue() {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
}

func etAdvanceDrain(_ scheduler: ManualScheduler, by interval: TimeInterval = 1.0) {
    scheduler.advance(by: interval)
    etDrainMainQueue()
}
