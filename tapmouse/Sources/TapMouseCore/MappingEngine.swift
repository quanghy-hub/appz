import Foundation

public enum MappingEvent: Hashable, Sendable {
    case buttonDown(MouseButton)
    case buttonUp(MouseButton)
    case scroll(ScrollDirection)
}

public enum MappingDecision: Equatable, Sendable {
    case passThrough
    case block
    case consumeButtonAction(blockOriginalInput: Bool)
    case executeAction(UserAction, blockOriginalInput: Bool)

    public var shouldBlockOriginalInput: Bool {
        switch self {
        case .passThrough:
            false
        case .block:
            true
        case let .consumeButtonAction(blockOriginalInput):
            blockOriginalInput
        case let .executeAction(_, blockOriginalInput):
            blockOriginalInput
        }
    }

    public var consumesButtonAction: Bool {
        switch self {
        case .block, .consumeButtonAction, .executeAction:
            true
        case .passThrough:
            false
        }
    }
}

public protocol Clock: Sendable {
    func now() -> Date
}

public struct SystemClock: Clock, Sendable {
    public init() {}
    public func now() -> Date {
        Date()
    }
}

/// Hạn của state trong `MappingEngine` khi UP vật lý bị mất (tap bị tắt, app treo, người dùng
/// chuyển máy...). Trước đây `_activePrimaryButton`/`consumedSecondaryButtons` chỉ được xoá khi
/// có đúng UP → mất một UP là "khoá cứng" combo/button mãi mãi.
public struct MappingEngineTimeouts: Equatable, Sendable {
    /// Không có sự kiện nào liên quan tới primary đang giữ trong khoảng này → coi như UP đã mất
    /// và xoá state (nút phụ bị chiếm cũng được giảI phóng theo).
    public var staleStateTimeout: TimeInterval

    public init(staleStateTimeout: TimeInterval = 30) {
        self.staleStateTimeout = staleStateTimeout
    }
}

public final class MappingEngine: @unchecked Sendable {
    private var _activePrimaryButton: MouseButton?
    /// Ring buffer giới hạn 64 phần tử — chỉ dùng bởi test / debug, không ảnh hưởng decision của engine.
    private static let executedActionsCapacity = 64
    private var _executedActions: [UserAction] = []
    private var consumedSecondaryButtons: [MouseButton: Bool] = [:]
    /// Thời điểm (theo `Clock` được inject) của lần ghi gần nhất — dùng để expire state cũ.
    private var _activePrimarySince: Date?
    private var consumedSecondarySince: [MouseButton: Date] = [:]
    private var lastScrollTimes: [ScrollDirection: Date] = [:]
    private var accumulatedScrollSteps: [ScrollDirection: Int] = [:]
    private let clock: Clock
    private let timeouts: MappingEngineTimeouts
    private let lock = NSLock()

    public var activePrimaryButton: MouseButton? {
        lock.lock(); defer { lock.unlock() }
        expireStaleStateIfNeeded(now: clock.now())
        return _activePrimaryButton
    }

    public var executedActions: [UserAction] {
        lock.lock(); defer { lock.unlock() }
        return _executedActions
    }

    /// Số mục state đang giữ (primary + nút phụ bị chiếm + scroll). Trần cứng:
    /// 1 primary + 4 nút phụ + 2 hướng scroll + 1 cửa sổ scroll → không bao giờ phình theo số event.
    /// Dùng bởi `MappingEngineMemoryTests`/property test để khẳng định state có biên (B4).
    var trackedStateCount: Int {
        lock.lock(); defer { lock.unlock() }
        return (_activePrimaryButton == nil ? 0 : 1)
            + consumedSecondaryButtons.count
            + lastScrollTimes.count
            + accumulatedScrollSteps.count
    }

    public init(clock: Clock = SystemClock(), timeouts: MappingEngineTimeouts = MappingEngineTimeouts()) {
        self.clock = clock
        self.timeouts = timeouts
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        _activePrimaryButton = nil
        _activePrimarySince = nil
        _executedActions.removeAll()
        consumedSecondaryButtons.removeAll()
        consumedSecondarySince.removeAll()
        lastScrollTimes.removeAll()
        accumulatedScrollSteps.removeAll()
    }

    @discardableResult
    public func handle(_ event: MappingEvent, settings: HoldComboSettings) -> MappingDecision {
        lock.lock(); defer { lock.unlock() }
        expireStaleStateIfNeeded(now: clock.now())
        return handleLocked(event, settings: settings)
    }

    /// Xoá state đã quá `timeouts.staleStateTimeout`: UP bị mất không được phép khoá nút mãi mãi.
    /// Gọi ở đầu mọi `handle` (trong lock) để mọi quyết định đều thấy state đã được dọn.
    private func expireStaleStateIfNeeded(now: Date) {
        let timeout = timeouts.staleStateTimeout
        guard timeout > 0 else { return }

        if let since = _activePrimarySince, now.timeIntervalSince(since) > timeout {
            let button = _activePrimaryButton
            clearActivePrimaryState()
            // UP vật lý của primary bị mất → không bao giờ có UP của nút phụ bị chiếm nữa,
            // nên chúng được giải phóng theo. (I12 vẫn do `PressLedger` chốt cho cú bấm đã lỡ dở.)
            clearConsumedSecondaries()
            if let button {
                TapMouseFileLog.shared.write(
                    "MappingEngine: expired stale primary \(button.displayName) after \(Int(timeout))s without events (lost UP)"
                )
            }
            return
        }

        for (button, since) in consumedSecondarySince where now.timeIntervalSince(since) > timeout {
            consumedSecondaryButtons.removeValue(forKey: button)
            consumedSecondarySince.removeValue(forKey: button)
            TapMouseFileLog.shared.write(
                "MappingEngine: expired stale consumed secondary \(button.displayName) after \(Int(timeout))s without UP"
            )
        }
    }

    private func clearActivePrimaryState() {
        _activePrimaryButton = nil
        _activePrimarySince = nil
        lastScrollTimes.removeAll()
        accumulatedScrollSteps.removeAll()
    }

    private func clearConsumedSecondaries() {
        consumedSecondaryButtons.removeAll()
        consumedSecondarySince.removeAll()
    }

    @discardableResult
    private func handleLocked(_ event: MappingEvent, settings: HoldComboSettings) -> MappingDecision {
        // Còn primary đang giữ → bất kỳ sự kiện nào cũng là "còn sống", gia hạn mốc expire.
        if _activePrimaryButton != nil {
            _activePrimarySince = clock.now()
        }

        switch event {
        case let .buttonDown(button):
            guard button.canBeHoldComboPrimary || _activePrimaryButton != nil else {
                return .passThrough
            }

            // Hợp đồng: khi đã có primary đang giữ, một nút khác DOWN **không bao giờ** được
            // promote thành primary — nó chỉ được xét như secondary của hold-combo.
            // Lý do: combo là "giữ B1 + bấm B2"; promote B2 sẽ khiến một cú bấm có 2 chủ
            // (B1 vẫn đang giữ, UP B1 sẽ đóng session của B2) → vi phạm I1 "một cú = một kết quả".
            // Nếu không khớp mapping nào, DOWN/UP của nút phụ đi native (passThrough).
            if let activePrimary = _activePrimaryButton, activePrimary != button {
                return resolveButtonSecondary(button, settings: settings)
            }

            guard settings.layer(for: button)?.enabled == true else {
                return .passThrough
            }

            _activePrimaryButton = button
            _activePrimarySince = clock.now()
            return .passThrough

        case let .buttonUp(button):
            if let shouldBlockOriginalInput = consumedSecondaryButtons.removeValue(forKey: button) {
                consumedSecondarySince.removeValue(forKey: button)
                return .consumeButtonAction(blockOriginalInput: shouldBlockOriginalInput)
            }

            if _activePrimaryButton == button {
                // I1/I12 (no lost release): **không** xoá entry của nút phụ đã bị chiếm ở đây.
                // Xoá sớm thì UP của nút phụ (nhả sau primary) sẽ passThrough trong khi app chưa
                // từng nhận DOWN của nó → cú bấm một nửa, app giữ nút mãi. Entry chỉ mất khi
                // chính nút đó UP, hoặc khi state quá `staleStateTimeout`.
                clearActivePrimaryState()
            }
            return .passThrough

        case let .scroll(direction):
            guard _activePrimaryButton != nil else {
                return .passThrough
            }
            return resolveScrollSecondary(direction, settings: settings)
        }
    }

    public func isActivePrimary(_ button: MouseButton) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return _activePrimaryButton == button
    }

    /// Nút phụ đã bị combo chiếm DOWN (sẽ nuốt cả UP tương ứng).
    /// Controller dùng để nuốt luôn dragged của nút này: DOWN+UP bị nuốt
    /// mà dragged lọt xuống app sẽ thành drag mồ côi không bao giờ nhả (I1).
    public func isConsumedSecondary(_ button: MouseButton) -> Bool {
        lock.lock(); defer { lock.unlock() }
        expireStaleStateIfNeeded(now: clock.now())
        return consumedSecondaryButtons[button] != nil
    }

    private func resolveButtonSecondary(
        _ button: MouseButton,
        settings: HoldComboSettings
    ) -> MappingDecision {
        // Nút phụ đang được giữ (DOWN trước chưa có UP) → DOWN lặp lại là double-fire,
        // chỉ được consume chứ không bắn action lần nữa. Nhánh scroll đã có gate
        // (`scrollStepThreshold`/`scrollRepeatIntervalMS`), nút thì trước đây không có.
        if let blockOriginalInput = consumedSecondaryButtons[button] {
            consumedSecondarySince[button] = clock.now()
            TapMouseFileLog.shared.write(
                "MappingEngine: repeated DOWN \(button.displayName) while held — consumed without firing again"
            )
            return .consumeButtonAction(blockOriginalInput: blockOriginalInput)
        }

        let decision = resolveSecondary(.button(button), settings: settings)
        guard case .passThrough = decision else {
            consumedSecondaryButtons[button] = decision.shouldBlockOriginalInput
            consumedSecondarySince[button] = clock.now()
            return decision
        }
        return decision
    }

    private func resolveScrollSecondary(
        _ direction: ScrollDirection,
        settings: HoldComboSettings
    ) -> MappingDecision {
        let secondary = SecondaryInput.scroll(direction)
        guard let activePrimary = _activePrimaryButton,
              let mapping = settings.mapping(primaryButton: activePrimary, secondary: secondary),
              mapping.isActive,
              let action = mapping.effectiveAction
        else {
            return .passThrough
        }

        let now = clock.now()
        let minInterval = Double(settings.timing.scrollRepeatIntervalMS) / 1000.0
        let threshold = max(1, settings.timing.scrollStepThreshold)

        let steps = (accumulatedScrollSteps[direction] ?? 0) + 1
        accumulatedScrollSteps[direction] = steps

        let lastTime = lastScrollTimes[direction] ?? .distantPast
        let timePassed = now.timeIntervalSince(lastTime)

        if steps >= threshold, timePassed >= minInterval {
            accumulatedScrollSteps[direction] = 0
            lastScrollTimes[direction] = now
            appendExecutedAction(action)
            return .executeAction(action, blockOriginalInput: settings.blockOriginalSecondaryInput)
        } else {
            return .consumeButtonAction(blockOriginalInput: settings.blockOriginalSecondaryInput)
        }
    }

    private func resolveSecondary(
        _ secondary: SecondaryInput,
        settings: HoldComboSettings
    ) -> MappingDecision {
        guard let activePrimary = _activePrimaryButton,
              let mapping = settings.mapping(primaryButton: activePrimary, secondary: secondary),
              mapping.isActive,
              let action = mapping.effectiveAction
        else {
            return .passThrough
        }

        appendExecutedAction(action)
        return .executeAction(action, blockOriginalInput: settings.blockOriginalSecondaryInput)
    }

    /// Thêm action vào ring buffer; xóa phần tử cũ nhất khi vượt giới hạn (B4).
    private func appendExecutedAction(_ action: UserAction) {
        // #40: ring buffer is a debug/test recorder only — no cost in release builds.
        #if DEBUG
            if _executedActions.count >= MappingEngine.executedActionsCapacity {
                _executedActions.removeFirst()
            }
            _executedActions.append(action)
        #endif
    }
}
