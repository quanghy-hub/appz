import AppKit
import ApplicationServices
import AppzPermissions
import Darwin
import Foundation
import os
import TapMouseCore

// MARK: - Mouse Gesture State Machine

/*
 IDLE
   |
   | B1 DOWN
   v
 PENDING (Bắt đầu quan sát cử chỉ, hẹn giờ t1)
   |
   +----------------------+----------------------+----------------------+
   |                      |                      |
   | B1 UP < t1           | B2 DOWN < t1         | t = t1
   |                      |                      |
   v                      v                      v
 SHORT CLICK             COMBO               HOLD CHECK
   |                                             |
   | Double ON?                         +--------+
   |                                    |
   | YES                                | HOLD (not released yet)
   v                                    v
 CLICK_PENDING                         HOLD
   |                                     |
   +-------------------+                 | B1 UP (I5): Long Hold ran → close;
   |                   |                 |           no Long Hold yet → single/native
   | B1 DOWN < t2      | t2 expires
   v                   v
 SECOND_CLICK         SINGLE
   |               (Click đơn)
   | B1 UP
   v
 DOUBLE
 (Double click)
 */

let tapMouseGeneratedEventTag = TapMouseConstants.eventSourceTag

enum PrimaryPressSessionState: Equatable {
    case pending
    case hold
    case clickPending
    case secondClick
    case consumedByCombo
    case closed
}

final class PrimaryPressSession {
    let button: MouseButton
    var nativeDownEvent: CGEvent
    let createdAt = Date()
    var lastActivity = Date()
    var nativeUpEvent: CGEvent?
    var t1WorkItem: (any ScheduledTask)?
    var t2WorkItem: (any ScheduledTask)?
    var longHoldWorkItem: (any ScheduledTask)?
    var watchdogWorkItem: (any ScheduledTask)?
    var didDrag = false
    var dragForwarded = false
    var longHoldFired = false
    private(set) var state: PrimaryPressSessionState = .pending

    init(button: MouseButton, downEvent: CGEvent) {
        self.button = button
        nativeDownEvent = downEvent
    }

    func transition(to newState: PrimaryPressSessionState) {
        guard state != .closed else { return }
        state = newState
    }

    func cancelAllTimers() {
        t1WorkItem?.cancel()
        t1WorkItem = nil
        t2WorkItem?.cancel()
        t2WorkItem = nil
        longHoldWorkItem?.cancel()
        longHoldWorkItem = nil
        watchdogWorkItem?.cancel()
        watchdogWorkItem = nil
    }
}

/// Đo thời gian mỗi lần xử lý callback của event tap (Instruments > os_signpost, subsystem com.tapmouse.TapMouse).
/// Callback chậm quá ngưỡng của hệ thống sẽ làm macOS tắt tap (tapDisabledByTimeout), nên đây là chỉ số cần theo dõi.
private let tapSignposter = OSSignposter(subsystem: "com.tapmouse.TapMouse", category: "EventTap")

/// Bộ điều khiển event tap. **Main thread only**: tap được gắn vào main run loop (`CFRunLoopGetMain()`)
/// nên callback, timer (qua `Scheduler`) và mọi truy cập state đều chạy trên main thread; không có lock vì không có
/// data race. Không được chặn lâu trong callback (không sleep, không IPC, không chạy Process).
final class EventTapController {
    var holdComboSettings: HoldComboSettings
    private var mouseScrollSettings: MouseScrollSettings
    var buttonClickRecognizer: ButtonClickActionRecognizer
    let mappingEngine: MappingEngine
    let actionRunner: ActionRunner
    var activeSessions: [MouseButton: PrimaryPressSession] = [:]
    // Bounce/chatter tracking (shared với path recognizer qua setting minimumDoubleClickInterval)
    var lastPrimaryUp: [MouseButton: (date: Date, location: CGPoint)] = [:]
    var bounceIgnoredPresses: Set<MouseButton> = []
    var inputNormalizer: MouseInputNormalizer
    var pendingReleaseEvents: [MouseButton: CGEvent] = [:]
    var pendingReleaseWorkItems: [MouseButton: ScheduledTask] = [:]
    var pendingReleaseDecisions: [MouseButton: MappingDecision] = [:]
    var pendingReleaseWasActivePrimary: Set<MouseButton> = []
    // Replay DOWN đã post nhưng UP hoãn 40ms (I2) chưa kịp chạy.
    // Session đã xóa khỏi activeSessions nên releaseSuppressedButtons
    // không thấy được — phải track riêng để stop/reset flush đồng bộ,
    // nếu không process chết trước 40ms sẽ để lại DOWN mồ côi → drag dính.
    var pendingReplayUps: [CGEvent] = []
    // I12: app đã nhận DOWN của cú bấm hiện tại hay chưa, theo từng nút. Chốt ở settlePress.
    var pressLedger = PressLedger()
    /// Cache quyền Accessibility — làm mới định kỳ, không gọi IPC trên mỗi event.
    var trustCache: AccessibilityTrustCache
    /// Scheduler dùng để hẹn giờ replay UP (40ms). Injectable cho tests.
    var replayScheduler: Scheduler
    /// Scheduler dùng để hẹn giờ session (t1, t2, longHold, watchdog). Injectable cho tests.
    var sessionScheduler: Scheduler
    /// Poster dùng để gửi CGEvent. Default = `event.post(tap: .cgSessionEventTap)`.
    /// Injectable để tests capture event mà không cần hệ thống.
    var eventPoster: (CGEvent) -> Void
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var workspaceObservers: [NSObjectProtocol] = []
    /// Số lần đã bật lại tap sau `tapDisabledByTimeout` (dùng cho backoff; reset khi tap chạy lại bình thường).
    private var tapReEnableAttempt = 0

    init(
        holdComboSettings: HoldComboSettings,
        buttonActionSettings: ButtonActionSettings,
        mouseScrollSettings: MouseScrollSettings,
        mappingEngine: MappingEngine,
        actionRunner: ActionRunner,
        trustCacheScheduler: Scheduler = MainQueueScheduler.shared,
        replayScheduler: Scheduler = MainQueueScheduler.shared,
        sessionScheduler: Scheduler = MainQueueScheduler.shared
    ) {
        self.holdComboSettings = holdComboSettings
        self.mouseScrollSettings = mouseScrollSettings
        buttonClickRecognizer = ButtonClickActionRecognizer(
            settings: buttonActionSettings,
            actionRunner: actionRunner
        )
        self.mappingEngine = mappingEngine
        self.actionRunner = actionRunner
        self.replayScheduler = replayScheduler
        self.sessionScheduler = sessionScheduler
        // Filter bounce của normalizer lấy từ settings (trước đây là hằng số nằm cứng trong code).
        self.inputNormalizer = MouseInputNormalizer(
            configuration: Self.normalizerConfiguration(timing: buttonActionSettings.timing)
        )
        // eventPoster default: post vào cgSessionEventTap.
        // Chỉ chạy trên main thread (cùng run loop event tap), không có data race.
        self.eventPoster = { $0.post(tap: .cgSessionEventTap) }
        // trustCache: provider mặc định gọi AXIsProcessTrusted() một lần để khởi tạo.
        self.trustCache = AccessibilityTrustCache(
            scheduler: trustCacheScheduler,
            provider: { MacPermissionType.accessibility.isGranted }
        )
    }

    deinit {
        stop()
    }

    func updateSettings(
        holdCombo: HoldComboSettings,
        buttonActions: ButtonActionSettings,
        mouseScroll: MouseScrollSettings
    ) {
        flushPendingReleases()
        holdComboSettings = holdCombo
        mouseScrollSettings = mouseScroll
        buttonClickRecognizer.updateSettings(buttonActions)
        inputNormalizer.updateConfiguration(Self.normalizerConfiguration(timing: buttonActions.timing))
    }

    /// Ngưỡng bounce của normalizer lấy từ settings (0 = tắt filter, xem `STATE_MACHINE.md` I4).
    static func normalizerConfiguration(timing: ButtonActionTiming) -> MouseInputNormalizerConfiguration {
        MouseInputNormalizerConfiguration(
            releaseGracePeriod: TapMouseConstants.bounceGracePeriod,
            maximumBouncePressDuration: timing.maximumBouncePressDuration,
            maximumBounceDistance: timing.maximumBounceDistance
        )
    }

    /// Trả về `false` khi `CGEvent.tapCreate` thất bại để `RuntimeManager` retry có backoff
    /// (trước đây fail vẫn được coi như đã start).
    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else {
            return true
        }

        let events = [
            CGEventType.leftMouseDown,
            CGEventType.leftMouseUp,
            CGEventType.leftMouseDragged,
            CGEventType.rightMouseDown,
            CGEventType.rightMouseUp,
            CGEventType.rightMouseDragged,
            CGEventType.otherMouseDown,
            CGEventType.otherMouseUp,
            CGEventType.otherMouseDragged,
            CGEventType.scrollWheel
        ]

        let eventMask = events.reduce(CGEventMask(0)) { mask, type in
            mask | (1 << CGEventMask(type.rawValue))
        }

        let userInfo = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: eventTapCallback,
            userInfo: userInfo
        ) else {
            let code = errno
            let reason = String(cString: strerror(code))
            tapMouseLog("EventTapController: CGEvent.tapCreate failed (errno=\(code): \(reason)) - check Accessibility permission")
            TapMouseFileLog.shared.write("EventTapController: CGEvent.tapCreate failed errno=\(code) (\(reason))")
            return false
        }

        eventTap = tap
        // A4: start trustCache chỉ sau khi tap tạo thành công để tránh timer/observer mồ côi.
        trustCache.start()
        if let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) {
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        setupWorkspaceObservers()
        CGEvent.tapEnable(tap: tap, enable: true)
        tapReEnableAttempt = 0
        return true
    }

    func stop() {
        removeWorkspaceObservers()
        flushPendingReleases()
        resetInputState()
        trustCache.stop()
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
    }

    private func setupWorkspaceObservers() {
        removeWorkspaceObservers()
        let center = NSWorkspace.shared.notificationCenter
        let notifications: [NSNotification.Name] = [
            NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.willSleepNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.screensDidWakeNotification
        ]
        // Observer chạy trên main queue, cùng luồng với mọi truy cập khác của EventTapController (như MainQueue).
        let reset: () -> Void = { [weak self] in
            self?.resetInputState()
        }
        nonisolated(unsafe) let resetOnMain = reset
        for name in notifications {
            let obs = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                resetOnMain()
            }
            workspaceObservers.append(obs)
        }
    }

    private func removeWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            center.removeObserver(obs)
        }
        workspaceObservers.removeAll()
    }

    /// Bật lại tap sau `tapDisabledByTimeout` với backoff luỹ thừa có trần.
    /// Dùng `sessionScheduler` (inject được) thay vì `DispatchQueue.main` để test điều khiển được thời gian.
    func scheduleTapReEnable() {
        tapReEnableAttempt += 1
        let attempt = tapReEnableAttempt
        let delay = EventTapRetryPolicy.reEnableDelay(attempt: attempt)
        TapMouseFileLog.shared.write("Event tap re-enable scheduled in \(delay)s (attempt \(attempt))")
        sessionScheduler.schedule(after: delay) { [weak self] in
            guard let self, let tap = self.eventTap else { return }
            TapMouseFileLog.shared.write("Event tap re-enabled (attempt \(attempt))")
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    /// Entry point nội bộ dành cho test: bỏ qua proxy thật (không cài tap), dùng ManualScheduler.
    func handleForTesting(type: CGEventType, event: CGEvent) -> Bool {
        // Proxy không được dùng trong handle() (tham số _) nên giá trị không quan trọng;
        // dùng giá trị khác 0 để tránh force-unwrap.
        guard let dummyProxy = OpaquePointer(bitPattern: 1) else { return false }
        return handle(proxy: dummyProxy, type: type, event: event) == nil
    }

    fileprivate func handle(proxy _: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let signpost = tapSignposter.beginInterval("handle")
        defer { tapSignposter.endInterval("handle", signpost) }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let reason = type == .tapDisabledByTimeout ? "timeout" : "user input"
            TapMouseFileLog.shared.write("Event tap disabled by \(reason) — events pass through raw until re-enabled")
            resetInputState()
            trustCache.refresh()
            if type == .tapDisabledByUserInput {
                // Người dùng tắt tap: bật lại ngay là đúng ý.
                tapReEnableAttempt = 0
                if let eventTap {
                    CGEvent.tapEnable(tap: eventTap, enable: true)
                }
            } else {
                // macOS tắt tap khi callback chạy quá lâu. Bật lại ngay lập tức dễ rơi vào vòng
                // lặp nóng (chậm → tắt → bật ngay → tắt tiếp) → luôn trễ theo backoff.
                scheduleTapReEnable()
            }
            return Unmanaged.passUnretained(event)
        }

        // Tap đang chạy bình thường trở lại → reset chuỗi backoff.
        tapReEnableAttempt = 0

        if event.getIntegerValueField(.eventSourceUserData) == tapMouseGeneratedEventTag {
            // Sự kiện TapMouse tự post (replay, release) tới app: ghi sổ để UP/dragged thật sau đó khớp với nó.
            if let press = PressEvent(type: type, event: event) {
                pressLedger.recordSynthetic(press.phase, button: press.button)
            }
            return Unmanaged.passUnretained(event)
        }

        guard trustCache.isGranted else {
            if !activeSessions.isEmpty {
                resetInputState()
            }
            pressLedger.reset()
            return Unmanaged.passUnretained(event)
        }

        if type == .leftMouseDragged || type == .rightMouseDragged || type == .otherMouseDragged {
            return settlePress(handleDragged(type: type, event: event), type: type, event: event)
        }

        if type == .scrollWheel, event.isDiscreteMouseWheelScroll {
            if mouseScrollSettings.invertWheelDirection {
                event.reverseMouseWheelVerticalDirection()
            }
            event.applyVerticalScrollSettings(mouseScrollSettings)
        }

        guard let mappingEvent = MappingEvent(cgEventType: type, event: event) else {
            return Unmanaged.passUnretained(event)
        }

        if normalizesInput(mappingEvent, event: event) {
            // Normalizer giữ UP lại (chống chatter) rồi tự giao qua deliverPendingRelease, chốt I12 ở đó.
            return nil
        }

        return settlePress(process(mappingEvent, event: event), type: type, event: event)
    }

    /// Điểm ra duy nhất của mọi DOWN/dragged/UP thật (I12): quyết định của FSM chỉ được giữ khi nó
    /// không để app nhận một nửa cú bấm.
    private func settlePress(_ result: Unmanaged<CGEvent>?, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard let press = PressEvent(type: type, event: event) else {
            return result
        }
        let delivers = settlePressDelivery(press.phase, button: press.button, fsmPasses: result != nil)
        return delivers ? result ?? Unmanaged.passUnretained(event) : nil
    }

    /// Áp `PressLedger` lên quyết định của FSM; trả về sự kiện có tới app hay không.
    func settlePressDelivery(_ phase: PressLedger.Phase, button: MouseButton, fsmPasses: Bool) -> Bool {
        switch pressLedger.resolve(phase, button: button, fsmPasses: fsmPasses) {
        case .keep:
            return fsmPasses
        case .forcePass:
            if phase == .up {
                // Cú bấm đã chạy native: không được ra thêm action nào (một cú = một kết quả).
                buttonClickRecognizer.cancel(button: button)
                TapMouseFileLog.shared.write("FSM ledger UP \(button.displayName) released — its DOWN reached the app (I12)")
            }
            return true
        case .forceSwallow:
            if phase == .up {
                TapMouseFileLog.shared.write("FSM ledger UP \(button.displayName) swallowed — the app never got its DOWN (I12)")
            }
            return false
        }
    }

    /// Sự kiện kéo chuột: thuộc về session của nút (nuốt, chuyển tiếp, hoặc mở drag native khi vượt ngưỡng).
    private func handleDragged(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let button: MouseButton
        switch type {
        case .leftMouseDragged:
            button = .left
        case .rightMouseDragged:
            button = .right
        default:
            let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
            // C2: nếu buttonNumber không khớp với MouseButton nào đã biết,
            // event phải đi qua không bị chấn (I12). Dùng ?? .middle có thể claim
            // sai session của .middle hoặc suppress drag không liên quan.
            guard let resolvedButton = MouseButton(rawValue: Int(buttonNumber)) else {
                return Unmanaged.passUnretained(event)
            }
            button = resolvedButton
        }
        if let session = activeSessions[button] {
            guard !PressGestureExclusion.blocks(
                incoming: .drag,
                dragForwarded: session.dragForwarded,
                comboConsumed: session.state == .consumedByCombo,
                longHoldFired: session.longHoldFired
            ) else {
                // Combo/Long Hold đã chiếm cú bấm → drag này thuộc về app, nuốt
                return nil
            }
            if session.dragForwarded {
                session.lastActivity = Date()
                return Unmanaged.passUnretained(event)
            }
            // Chưa công nhận drag: chỉ post native down khi di chuyển THẬT
            // vượt ngưỡng. Rung tay nhỏ khi giữ B1 (khi nghiêng wheel) không
            // được mở menu sớm → mỗi cú chỉ ra một kết quả (drag→menu, B2→combo).
            let downLocation = session.nativeDownEvent.location
            let distance = hypot(event.location.x - downLocation.x, event.location.y - downLocation.y)
            guard distance >= TapMouseConstants.dragActivationDistance else {
                return nil
            }
            session.didDrag = true
            session.dragForwarded = true
            session.lastActivity = Date()
            postNativeDown(session.nativeDownEvent)
            return Unmanaged.passUnretained(event)
        }
        if mappingEngine.activePrimaryButton == button || mappingEngine.isConsumedSecondary(button) {
            // DOWN của nút này đã bị combo nuốt → dragged cũng phải nuốt (I1).
            // Nếu lọt dragged mà nuốt UP, app kẹt drag mồ côi chỉ Esc mới hủy.
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    func process(_ mappingEvent: MappingEvent, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Ghi lại UP vật lý để làm mốc chống nhiễu cho DOWN kế tiếp.
        // CHỈ ghi khi TapMouse đang quản lý nút này (có session hoặc có mapping trong recognizer):
        // nút không được quản lý (ví dụ left click không có mapping) phải pass-through hoàn toàn.
        // Nếu ghi UP của left drag rồi user click lại < 80ms ở cùng vị trí → bounce-suppress DOWN,
        // UP sau đó cũng bị nuốt → NSDraggingSession không nhận mouseUp → drag dính, chỉ Esc hủy.
        if case let .buttonUp(button) = mappingEvent,
           activeSessions[button]?.didDrag != true,
           activeSessions[button] != nil || buttonClickRecognizer.handles(button)
        {
            lastPrimaryUp[button] = (date: Date(), location: event.location)
        }

        // B1 DOWN đến quá nhanh sau UP cuối ở cùng vị trí → nhiễu contact, bỏ qua cú bấm này
        if case let .buttonDown(button) = mappingEvent {
            bounceIgnoredPresses.remove(button)
            if shouldSuppressBounceDown(button, event: event) {
                bounceIgnoredPresses.insert(button)
                TapMouseFileLog.shared.write("FSM bounce-skip DOWN \(button.displayName)")
                return nil
            }
        }

        // B1 UP with active session → session state machine
        if case let .buttonUp(button) = mappingEvent, let session = activeSessions[button] {
            TapMouseFileLog.shared.write(
                "FSM UP \(button.displayName) state=\(session.state) drag=\(session.didDrag)"
                    + " dragForwarded=\(session.dragForwarded) longHold=\(session.longHoldFired)"
            )
            return handleSessionButtonUp(button, session: session, event: event)
        }

        // B1 DOWN with active session → only meaningful for clickPending (second click)
        if case let .buttonDown(button) = mappingEvent, let session = activeSessions[button] {
            TapMouseFileLog.shared.write("FSM DOWN \(button.displayName) state=\(session.state)")
            return handleSessionButtonDown(button, session: session, event: event)
        }

        // No session for this button → route through MappingEngine
        let activePrimaryBeforeDecision = mappingEngine.activePrimaryButton
        let decision = mappingEngine.handle(mappingEvent, settings: holdComboSettings)
        return processDecision(mappingEvent, event: event, decision: decision, activePrimaryBeforeDecision: activePrimaryBeforeDecision)
    }
}

private let eventTapCallback: CGEventTapCallBack = { proxy, type, event, userInfo in
    guard let userInfo else {
        return Unmanaged.passUnretained(event)
    }

    let controller = Unmanaged<EventTapController>
        .fromOpaque(userInfo)
        .takeUnretainedValue()
    return controller.handle(proxy: proxy, type: type, event: event)
}

extension UserAction {
    var alwaysBlocksOriginalScrollInput: Bool {
        switch self {
        case let .catalogAction(actionId):
            actionId == "scroll_left" || actionId == "scroll_right"
        case .customShortcut, .openApp, .openURL, .shellCommand, .noAction:
            false
        }
    }
}
