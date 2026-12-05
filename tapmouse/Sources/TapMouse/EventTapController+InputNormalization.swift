import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import TapMouseCore

extension EventTapController {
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

        guard shouldNormalize(button),
              let sample = mouseInputSample(mappingEvent, event: event)
        else {
            return false
        }

        switch inputNormalizer.handle(sample) {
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

    func resetInputState() {
        // I10/I12: UP đang bị normalizer giữ lại phải được giao **trước** khi xoá state.
        // `pendingReleaseEvents.removeAll()` không giao UP sẽ biến DOWN đã tới app thành DOWN mồ côi
        // (drag dính, chỉ Esc hủy).
        flushPendingReleases()
        flushPendingReplayUps()
        releaseSuppressedButtons()
        for button in MouseButton.allCases {
            cancelPendingRelease(for: button)
            buttonClickRecognizer.cancel(button: button)
        }
        for session in activeSessions.values {
            session.cancelAllTimers()
            session.transition(to: .closed)
        }
        pendingReleaseEvents.removeAll()
        pendingReleaseWorkItems.removeAll()
        pendingReleaseDecisions.removeAll()
        pendingReleaseWasActivePrimary.removeAll()
        activeSessions.removeAll()
        lastPrimaryUp.removeAll()
        bounceIgnoredPresses.removeAll()
        inputNormalizer.reset()
        mappingEngine.reset()
        pressLedger.reset()
    }

    private func schedulePendingRelease(_ button: MouseButton, event: CGEvent, gracePeriod: TimeInterval) {
        cancelPendingRelease(for: button)
        pendingReleaseEvents[button] = event
        let task = replayScheduler.schedule(after: gracePeriod) { [weak self] in
            self?.flushPendingRelease(for: button)
        }
        pendingReleaseWorkItems[button] = task
    }

    private func flushPendingRelease(for button: MouseButton) {
        guard inputNormalizer.releasePending(for: button) != nil else {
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

    private func deliverPendingRelease(
        _ button: MouseButton,
        event: CGEvent?,
        mappingDecision: MappingDecision = .passThrough
    ) {
        guard let event else {
            return
        }
        // UP bị normalizer giữ lại cũng phải khớp với DOWN của nó (I12).
        let fsmPasses = processDelayedButtonUp(button, event: event, mappingDecision: mappingDecision) != nil
        guard settlePressDelivery(.up, button: button, fsmPasses: fsmPasses) else {
            return
        }
        event.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
        eventPoster(event)
    }

    private func cancelPendingRelease(for button: MouseButton) {
        pendingReleaseWorkItems.removeValue(forKey: button)?.cancel()
    }

    private func mouseInputSample(_ mappingEvent: MappingEvent, event: CGEvent) -> MouseInputSample? {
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
        for session in activeSessions.values {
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
            eventPoster(upEvent)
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
        eventPoster(down)
        // KHÔNG post down+up atomic cùng một batch: AppKit (NSMenu) xử lý cả hai
        // trong cùng một run-loop pass → menu tracking thoát ngay khi vừa mở,
        // để lại menu "zombie" không nhận click đóng. Tách UP sang pass sau để
        // app xử lý DOWN trước (mở menu tracking bình thường) rồi mới nhận UP.
        // Track UP đang hoãn để stop/reset flush đồng bộ: session đã xóa nên
        // releaseSuppressedButtons không thấy được, không track sẽ thành DOWN
        // mồ côi nếu process chết trước 40ms → drag dính, chỉ Esc mới hủy.
        pendingReplayUps.append(up)
        replayScheduler.schedule(after: TapMouseConstants.nativeClickUpSplitDelay) { [weak self] in
            guard let self else { return }
            // Post only nếu UP vẫn còn trong hàng chờ (chưa bị flushPendingReplayUps gọi trước).
            let wasPresent = pendingReplayUps.contains(where: { $0 === up })
            pendingReplayUps.removeAll(where: { $0 === up })
            if wasPresent {
                eventPoster(up)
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
            eventPoster(up)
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
        eventPoster(downCopy)
        // Ghi ngay, không chờ bản post vòng lại tap: dragged đang xử lý phải được qua (I12).
        if let press = PressEvent(type: downCopy.type, event: downCopy) {
            pressLedger.recordSynthetic(.down, button: press.button)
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
        eventPoster(upCopy)
        pressLedger.recordSynthetic(.up, button: button)
    }

    func shouldNormalize(_ button: MouseButton) -> Bool {
        if holdComboSettings.layer(for: button)?.enabled == true, button.canBeHoldComboPrimary {
            return false
        }
        return buttonClickRecognizer.handles(button)
    }
}
