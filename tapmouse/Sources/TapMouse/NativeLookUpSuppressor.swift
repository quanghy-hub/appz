import AppKit
import TapMouseCore

final class NativeLookUpSuppressor {
    private static let pressureEventType: CGEventType = .init(rawValue: TapMouseConstants.pressureEventTypeRawValue) ?? .otherMouseDown

    private static let pendingLock = NSLock()
    // Guarded by pendingLock: every read/write happens while holding it.
    private nonisolated(unsafe) static var _pendingSuppressClick = false
    private nonisolated(unsafe) static var _pendingSuppressTimestamp: TimeInterval = 0
    // I12: chỉ nuốt dragged/UP của cú bấm mà chính tap này đã nuốt DOWN. Pressure ≥3 ngón còn đến
    // giữa một cú bấm đã tới app (trackpad Force Touch phát pressure suốt lúc ấn); nuốt dragged/UP
    // của nó làm kéo không ăn và dính chuột.
    private nonisolated(unsafe) static var _pressLedger = PressLedger()
    // Con trỏ event tap — dùng để re-enable khi hệ thống tắt tap.
    private nonisolated(unsafe) static var _eventTap: CFMachPort?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var sleepObserver: NSObjectProtocol?

    func start() {
        guard eventTap == nil else {
            return
        }

        let eventTypes: [CGEventType] = [
            .leftMouseDown,
            .leftMouseUp,
            .leftMouseDragged,
            Self.pressureEventType
        ]
        let eventMask = eventTypes.reduce(CGEventMask(0)) { mask, type in
            mask | (1 << CGEventMask(type.rawValue))
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: nativeLookUpSuppressCallback,
            userInfo: nil
        ) else {
            tapMouseLog("Native Look Up suppressor could not start")
            return
        }

        eventTap = tap
        Self.pendingLock.lock()
        Self._eventTap = tap
        Self.pendingLock.unlock()
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        registerSleepObserver()
        tapMouseLog("Native Look Up suppressor started")
    }

    private func registerSleepObserver() {
        guard sleepObserver == nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        sleepObserver = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { _ in
            NativeLookUpSuppressor.resetPendingStateForSleep()
        }
    }

    private func removeSleepObserver() {
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
        sleepObserver = nil
    }

    /// Sleep must not let a pending suppress flag / press ledger survive and fire on wake.
    static func resetPendingStateForSleep() {
        pendingLock.lock()
        _pendingSuppressClick = false
        _pendingSuppressTimestamp = 0
        _pressLedger.reset()
        pendingLock.unlock()
    }

    func stop() {
        removeSleepObserver()
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        Self.pendingLock.lock()
        Self._pendingSuppressClick = false
        Self._pendingSuppressTimestamp = 0
        Self._pressLedger.reset()
        Self._eventTap = nil
        Self.pendingLock.unlock()
    }

    static func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Re-enable tap để không bị mất suppression silently sau khi hệ thống tắt nó.
            pendingLock.lock()
            let tap = _eventTap
            pendingLock.unlock()
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == TapMouseConstants.eventSourceTag {
            // Synthetic press (replay/drag native down/up posted by TapMouse): record it
            // in this tap's own ledger, mirroring the main tap, so tap-order flips
            // cannot swallow the dragged/UP of a synthetic-down press.
            pendingLock.lock()
            if let press = PressEvent(type: type, event: event) {
                _pressLedger.recordSynthetic(press.phase, button: press.button)
            }
            pendingLock.unlock()
            return Unmanaged.passUnretained(event)
        }

        let now = ProcessInfo.processInfo.systemUptime
        var isSuppressing = false
        pendingLock.lock()
        if _pendingSuppressClick {
            // Watchdog: auto-expire after 300ms if no leftMouseUp arrived,
            // or immediately if all fingers were lifted from trackpad.
            if (now - _pendingSuppressTimestamp > 0.3) || RawTouchTrackpadRecognizer.fingerCounts().active == 0 {
                _pendingSuppressClick = false
            } else {
                isSuppressing = true
            }
        }
        if type == .leftMouseUp {
            _pendingSuppressClick = false
        }
        var delivers = true
        if let press = PressEvent(type: type, event: event) {
            switch _pressLedger.resolve(press.phase, button: press.button, fsmPasses: !isSuppressing) {
            case .keep:
                delivers = !isSuppressing
            case .forcePass:
                delivers = true
            case .forceSwallow:
                delivers = false
            }
        }
        pendingLock.unlock()

        if !delivers {
            return nil
        }

        // #36: one lock for both counts.
        let counts = RawTouchTrackpadRecognizer.fingerCounts()
        let fingerCount = max(counts.active, counts.peak)

        if fingerCount >= 3, type == Self.pressureEventType {
            pendingLock.lock()
            _pendingSuppressClick = true
            _pendingSuppressTimestamp = now
            pendingLock.unlock()
            return nil
        }

        return Unmanaged.passUnretained(event)
    }
}

private let nativeLookUpSuppressCallback: CGEventTapCallBack = { _, type, event, _ in
    NativeLookUpSuppressor.handle(type: type, event: event)
}
