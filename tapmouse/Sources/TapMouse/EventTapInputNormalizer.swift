import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import TapMouseCore

/// Chuẩn hoá đầu vào (chống chatter/bounce) cho event tap: giữ UP trong grace period,
/// giao/nén các cú bấm đã hoãn, và post các sự kiện native replay/UP đã hoãn.
/// (Logic originally in EventTapController; dependencies injected via providers.)
/// chỉ khác là các dependency (scheduler, poster, engine…) được truyền vào qua provider
/// closure thay vì truy cập trực tiếp thuộc tính của controller. **Main thread only**
/// (cùng run loop với event tap), như controller sở hữu nó.
final class EventTapInputNormalizer {
    var normalizer: MouseInputNormalizer
    var pendingReleaseEvents: [MouseButton: CGEvent] = [:]
    var pendingReleaseWorkItems: [MouseButton: ScheduledTask] = [:]
    var pendingReleaseDecisions: [MouseButton: MappingDecision] = [:]
    var pendingReleaseWasActivePrimary: Set<MouseButton> = []
    var pendingReplayUps: [CGEvent] = []

    let mappingEngine: MappingEngine
    var replaySchedulerProvider: () -> Scheduler = { MainQueueScheduler.shared }
    var eventPosterProvider: () -> (CGEvent) -> Void = { { _ in } }
    var recordSyntheticPress: (PressLedger.Phase, MouseButton) -> Void = { _, _ in }
    var processDelayedButtonUpProvider: (MouseButton, CGEvent, MappingDecision) -> Unmanaged<CGEvent>? = { _, _, _ in nil }
    var settleUpDeliveryProvider: (MouseButton, Bool) -> Bool = { _, fsmPasses in fsmPasses }
    var activeSessionsProvider: () -> [MouseButton: PrimaryPressSession] = { [:] }
    var shouldNormalizeProvider: (MouseButton) -> Bool = { _ in false }
    var holdComboSettingsProvider: () -> HoldComboSettings = { .default }

    init(normalizer: MouseInputNormalizer, mappingEngine: MappingEngine) {
        self.normalizer = normalizer
        self.mappingEngine = mappingEngine
    }

    /// Chốt quyết định engine cho một UP logic bị hoãn (mang nguyên logic từ
    /// (logic moved from EventTapController into this file).
    func processLogicalButtonUp(_ button: MouseButton) -> MappingDecision {
        let wasActivePrimary = mappingEngine.isActivePrimary(button)
        let decision = mappingEngine.handle(.buttonUp(button), settings: holdComboSettingsProvider())
        pendingReleaseDecisions[button] = decision
        if wasActivePrimary {
            pendingReleaseWasActivePrimary.insert(button)
        } else {
            pendingReleaseWasActivePrimary.remove(button)
        }
        return decision
    }

    /// Xoá toàn bộ state giữ UP đã hoãn (gọi từ `resetInputState` của controller,
    /// đúng vị trí `pendingRelease*.removeAll()` cũ).
    func clearPendingReleases() {
        pendingReleaseEvents.removeAll()
        pendingReleaseWorkItems.removeAll()
        pendingReleaseDecisions.removeAll()
        pendingReleaseWasActivePrimary.removeAll()
    }

    private static let eventTimestampScale: TimeInterval = {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }()

    func normalizesInput(_ mappingEvent: MappingEvent, event: CGEvent) -> Bool {
        let button: MouseButton
        switch mappingEvent {
        case let .buttonDown(mappedButton), let .buttonUp(mappedButton):
            button = mappedButton
        case .scroll:
            return false
        }

        guard shouldNormalizeProvider(button),
              let sample = mouseInputSample(mappingEvent, event: event)
        else {
            return false
        }

        switch normalizer.handle(sample) {
        case .deliver:
            return false
        case let .delayRelease(button, gracePeriod):
            guard let pendingEvent = event.copy() else {
                return false
            }
            schedulePendingRelease(button, event: pendingEvent, gracePeriod: gracePeriod)
            return true
        case .deliverThenDeliver:
            cancelPendingRelease(for: button)
            // Let the engine learn the held UP now (sets decision/wasActivePrimary);
            // reading the pending-decision dict here could yield .passThrough because
            // processLogicalButtonUp was never called for this UP.
            let decision = processLogicalButtonUp(button)
            pendingReleaseDecisions.removeValue(forKey: button)
            pendingReleaseWasActivePrimary.remove(button)
            deliverPendingRelease(
                button,
                event: pendingReleaseEvents.removeValue(forKey: button),
                mappingDecision: decision
            )
            return false
        case .suppress:
            cancelPendingRelease(for: button)
            pendingReleaseEvents[button] = nil
            pendingReleaseDecisions.removeValue(forKey: button)
            pendingReleaseWasActivePrimary.remove(button)
            return true
        }
    }

    func flushPendingReleases() {
        for button in Array(pendingReleaseEvents.keys) {
            flushPendingRelease(for: button)
        }
    }

    func schedulePendingRelease(_ button: MouseButton, event: CGEvent, gracePeriod: TimeInterval) {
        cancelPendingRelease(for: button)
        pendingReleaseEvents[button] = event
        let task = replaySchedulerProvider().schedule(after: gracePeriod) { [weak self] in
            self?.flushPendingRelease(for: button)
        }
        pendingReleaseWorkItems[button] = task
    }

    func flushPendingRelease(for button: MouseButton) {
        guard normalizer.releasePending(for: button) != nil else {
            return
        }
        pendingReleaseWorkItems[button] = nil
        let decision = processLogicalButtonUp(button)
        // Xoá sau khi dùng: pendingReleaseDecisions được set bửi processLogicalButtonUp và không
        // bao giờ được xóa nếu không tường minh làm sạch ở đây. Giữ cũ sẽ lấn sật quyết định
        // của cú bấm tiếp theo nếu cùng nút.
        pendingReleaseDecisions.removeValue(forKey: button)
        pendingReleaseWasActivePrimary.remove(button)
        deliverPendingRelease(button, event: pendingReleaseEvents.removeValue(forKey: button), mappingDecision: decision)
    }

    func deliverPendingRelease(
        _ button: MouseButton,
        event: CGEvent?,
        mappingDecision: MappingDecision = .passThrough
    ) {
        guard let event else {
            return
        }
        // UP bị normalizer giữ lại cũng phải khớp với DOWN của nó (I12).
        let fsmPasses = processDelayedButtonUpProvider(button, event, mappingDecision) != nil
        guard settleUpDeliveryProvider(button, fsmPasses) else {
            return
        }
        event.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)
        eventPosterProvider()(event)
    }

    func cancelPendingRelease(for button: MouseButton) {
        pendingReleaseWorkItems.removeValue(forKey: button)?.cancel()
    }

    func mouseInputSample(_ mappingEvent: MappingEvent, event: CGEvent) -> MouseInputSample? {
        let phase: MouseInputPhase
        let button: MouseButton
        switch mappingEvent {
        case let .buttonDown(mappedButton):
            phase = .down
            button = mappedButton
        case let .buttonUp(mappedButton):
            phase = .up
            button = mappedButton
        case .scroll:
            return nil
        }

        return MouseInputSample(
            button: button,
            phase: phase,
            timestamp: Double(event.timestamp) * Self.eventTimestampScale,
            location: MouseInputLocation(x: event.location.x, y: event.location.y)
        )
    }

    func releaseSuppressedButtons() {
        for session in activeSessionsProvider().values {
            // A2: chỉ phát UP khi DOWN đã được gử cho app (dragForwarded == true).
            // Nếu DOWN bị nuốt (dragForwarded == false) thì phát UP là mồ côi — vi phạm I12.
            guard session.dragForwarded, let upEvent = session.nativeDownEvent.copy() else {
                continue
            }

            // #11/#21: single Core release-type gate.
            upEvent.type = PressLedger.releaseEventType(for: session.button)
            if session.button == .middle || session.button == .button3 || session.button == .button4 {
                upEvent.setIntegerValueField(.mouseEventButtonNumber, value: Int64(session.button.rawValue))
            }
            upEvent.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)
            // A1: dùng eventPoster để test có thể capture thay vì post thật lên hệ thống.
            eventPosterProvider()(upEvent)
        }
    }

    func postNativeClickTransaction(down: CGEvent, up upArg: CGEvent) {
        // #20: shared preparation (tag/type/location/timestamp) via Core plan.
        let plan = PressGestureExclusion.NativeClickReplayPlan()
        guard let prepared = prepareNativeClick(down: down, up: upArg, plan: plan) else {
            TapMouseFileLog.shared.write("FSM replay skipped: failed to copy event for up")
            return
        }
        let (downEvent, up) = (prepared.down, prepared.up)
        TapMouseFileLog.shared.write(
            "FSM replay native click downUpGapMs=\((up.timestamp - downEvent.timestamp) / 1_000_000)"
                + " at=(\(Int(up.location.x)),\(Int(up.location.y))) (up deferred)"
        )
        eventPosterProvider()(downEvent)
        // I2: UP deferred by plan.postUpDelay (never atomic with DOWN).
        pendingReplayUps.append(up)
        replaySchedulerProvider().schedule(after: plan.postUpDelay) { [weak self] in
            guard let self else { return }
            let wasPresent = pendingReplayUps.contains(where: { $0 === up })
            pendingReplayUps.removeAll(where: { $0 === up })
            if wasPresent {
                eventPosterProvider()(up)
            }
        }
    }

    /// Post đồng bộ mọi replay UP đang hoãn (gọi từ resetInputState ← stop()).
    /// Teardown là trường hợp ngoại lệ: chấp nhận UP đến sớm hơn 40ms để
    /// không bao giờ để lại DOWN mồ côi trong WindowServer.
    func flushPendingReplayUps() {
        guard !pendingReplayUps.isEmpty else { return }
        let count = pendingReplayUps.count
        for up in pendingReplayUps {
            eventPosterProvider()(up)
        }
        pendingReplayUps.removeAll()
        TapMouseFileLog.shared.write("FSM replay queue flushed \(count) deferred up(s) on reset/stop")
    }

    func postNativeDown(_ down: CGEvent) {
        guard let downCopy = down.copy() else {
            return
        }
        downCopy.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)
        TapMouseFileLog.shared.write("FSM drag native down posted")
        // A1: dùng eventPoster để test capture được.
        eventPosterProvider()(downCopy)
        // Ghi ngay, không chờ bản post vòng lại tap: dragged đang xử lý phải được qua (I12).
        if let press = PressEvent(type: downCopy.type, event: downCopy) {
            recordSyntheticPress(.down, press.button)
        }
    }

    func postNativeUp(_ down: CGEvent, button: MouseButton) {
        guard let upCopy = down.copy() else {
            return
        }
        // #11/#21: single Core release-type gate.
        upCopy.type = PressLedger.releaseEventType(for: button)
        if button == .middle || button == .button3 || button == .button4 {
            upCopy.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button.rawValue))
        }
        upCopy.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)
        TapMouseFileLog.shared.write("FSM drag native up posted for \(button.displayName)")
        eventPosterProvider()(upCopy)
        recordSyntheticPress(.up, button)
    }
}
