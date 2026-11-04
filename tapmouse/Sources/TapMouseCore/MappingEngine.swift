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

public final class MappingEngine: @unchecked Sendable {
    private var _activePrimaryButton: MouseButton?
    // Ring buffer giới hạn 64 phần tử — chỉ dùng bởi test / debug, không ảnh hưởng decision của engine.
    private static let executedActionsCapacity = 64
    private var _executedActions: [UserAction] = []
    private var consumedSecondaryButtons: [MouseButton: Bool] = [:]
    private var lastScrollTimes: [ScrollDirection: Date] = [:]
    private var accumulatedScrollSteps: [ScrollDirection: Int] = [:]
    private let clock: Clock
    private let lock = NSLock()

    public var activePrimaryButton: MouseButton? {
        lock.lock(); defer { lock.unlock() }
        return _activePrimaryButton
    }

    public var executedActions: [UserAction] {
        lock.lock(); defer { lock.unlock() }
        return _executedActions
    }

    public init(clock: Clock = SystemClock()) {
        self.clock = clock
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        _activePrimaryButton = nil
        _executedActions.removeAll()
        consumedSecondaryButtons.removeAll()
        lastScrollTimes.removeAll()
        accumulatedScrollSteps.removeAll()
    }

    @discardableResult
    public func handle(_ event: MappingEvent, settings: HoldComboSettings) -> MappingDecision {
        lock.lock(); defer { lock.unlock() }
        return handleLocked(event, settings: settings)
    }

    @discardableResult
    private func handleLocked(_ event: MappingEvent, settings: HoldComboSettings) -> MappingDecision {
        switch event {
        case let .buttonDown(button):
            guard button.canBeHoldComboPrimary || _activePrimaryButton != nil else {
                return .passThrough
            }

            if let activePrimary = _activePrimaryButton, activePrimary != button {
                return resolveButtonSecondary(button, settings: settings)
            }

            guard settings.layer(for: button)?.enabled == true else {
                return .passThrough
            }

            _activePrimaryButton = button
            return .passThrough

        case let .buttonUp(button):
            if let shouldBlockOriginalInput = consumedSecondaryButtons.removeValue(forKey: button) {
                return .consumeButtonAction(blockOriginalInput: shouldBlockOriginalInput)
            }

            if _activePrimaryButton == button {
                _activePrimaryButton = nil
                consumedSecondaryButtons.removeAll()
                lastScrollTimes.removeAll()
                accumulatedScrollSteps.removeAll()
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
        return consumedSecondaryButtons[button] != nil
    }

    private func resolveButtonSecondary(
        _ button: MouseButton,
        settings: HoldComboSettings
    ) -> MappingDecision {
        let decision = resolveSecondary(.button(button), settings: settings)
        guard case .passThrough = decision else {
            consumedSecondaryButtons[button] = decision.shouldBlockOriginalInput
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
        if _executedActions.count >= MappingEngine.executedActionsCapacity {
            _executedActions.removeFirst()
        }
        _executedActions.append(action)
    }
}
