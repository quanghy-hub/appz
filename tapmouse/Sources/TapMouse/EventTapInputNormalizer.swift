import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import TapMouseCore

/// Chuẩn hoá đầu vào (chống chatter/bounce) cho event tap: giữ UP trong grace period,
/// giao/nén các cú bấm đã hoãn, và post các sự kiện native replay/UP đã hoãn.
/// Tách ra từ `EventTapController+InputNormalization`; logic giữ nguyên 1-1,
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
    /// `EventTapController+DecisionRouting.processLogicalButtonUp`).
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
            let decision = pendingReleaseDecisions.removeValue(forKey: button) ?? .passThrough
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
        event.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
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

            switch session.button {
            case .left:
                upEvent.type = .leftMouseUp
            case .right:
                upEvent.type = .rightMouseUp
            case .middle, .button3, .button4:
                upEvent.type = .otherMouseUp
                upEvent.setIntegerValueField(
                    .mouseEventButtonNumber,
                    value: Int64(session.button.rawValue)
                )
            }
            upEvent.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
            // A1: dùng eventPoster để test có thể capture thay vì post thật lên hệ thống.
            eventPosterProvider()(upEvent)
        }
    }

    func postNativeClickTransaction(down: CGEvent, up upArg: CGEvent) {
        // Phòng thủ: nếu down và up là cùng một object, tạo bản sao độc lập cho up
        // trước khi cần mutate type. Nếu copy thất bại thì bỏ qua transaction.
        let up: CGEvent
        if upArg === down {
            guard let copied = down.copy() else {
                TapMouseFileLog.shared.write("FSM replay skipped: failed to copy event for up")
                return
            }
            up = copied
        } else {
            up = upArg
        }

        down.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)

        // Ensure up is guaranteed to be an UP event matching down
        switch down.type {
        case .leftMouseDown:
            up.type = .leftMouseUp
        case .rightMouseDown:
            up.type = .rightMouseUp
        case .otherMouseDown:
            up.type = .otherMouseUp
            let btn = down.getIntegerValueField(.mouseEventButtonNumber)
            up.setIntegerValueField(.mouseEventButtonNumber, value: btn)
        default:
            break
        }

        let upLocation = up.location
        down.location = upLocation
        up.location = upLocation

        let downTime = down.timestamp
        if up.timestamp <= downTime {
            up.timestamp = downTime + TapMouseConstants.nativeClickTimestampOffset
        }

        TapMouseFileLog.shared.write(
            "FSM replay native click downUpGapMs=\((up.timestamp - down.timestamp) / 1_000_000)"
                + " at=(\(Int(upLocation.x)),\(Int(upLocation.y))) (up deferred)"
        )
        eventPosterProvider()(down)
        // KHÔNG post down+up atomic cùng một batch: AppKit (NSMenu) xử lý cả hai
        // trong cùng một run-loop pass → menu tracking thoát ngay khi vừa mở,
        // để lại menu "zombie" không nhận click đóng. Tách UP sang pass sau để
        // app xử lý DOWN trước (mở menu tracking bình thường) rồi mới nhận UP.
        // Track UP đang hoãn để stop/reset flush đồng bộ: session đã xóa nên
        // releaseSuppressedButtons không thấy được, không track sẽ thành DOWN
        // mồ côi nếu process chết trước 40ms → drag dính, chỉ Esc mới hủy.
        pendingReplayUps.append(up)
        replaySchedulerProvider().schedule(after: TapMouseConstants.nativeClickUpSplitDelay) { [weak self] in
            guard let self else { return }
            // Post only nếu UP vẫn còn trong hàng chờ (chưa bị flushPendingReplayUps gọi trước).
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
        downCopy.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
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
        switch button {
        case .left:
            upCopy.type = .leftMouseUp
        case .right:
            upCopy.type = .rightMouseUp
        case .middle, .button3, .button4:
            upCopy.type = .otherMouseUp
            upCopy.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button.rawValue))
        }
        upCopy.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
        TapMouseFileLog.shared.write("FSM drag native up posted for \(button.displayName)")
        eventPosterProvider()(upCopy)
        recordSyntheticPress(.up, button)
    }
}
