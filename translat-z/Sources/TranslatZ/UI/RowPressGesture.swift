import AppKit

public struct RowPressGesture: Equatable, Sendable {
    public static let slop: CGFloat = UIConstants.Timing.dragThreshold

    public enum Action: Equatable, Sendable {
        case scheduleLongPress
        case cancelLongPress
        case fireTap
        case fireLongPress
    }

    public enum State: Equatable, Sendable {
        case idle
        case pressing(canPreview: Bool)
        case draggedBeyondSlop
        case longPressFired
    }

    public private(set) var state: State = .idle
    private var accumulatedDelta: CGPoint = .zero

    public init() {}

    @discardableResult
    public mutating func down(canPreview: Bool) -> Action? {
        state = .pressing(canPreview: canPreview)
        accumulatedDelta = .zero
        return canPreview ? .scheduleLongPress : nil
    }

    @discardableResult
    public mutating func dragged(delta: CGPoint) -> Action? {
        guard case let .pressing(canPreview) = state else { return nil }

        accumulatedDelta.x += delta.x
        accumulatedDelta.y += delta.y

        let exceededSlop = abs(accumulatedDelta.x) > Self.slop
            || abs(accumulatedDelta.y) > Self.slop
            || abs(delta.x) > Self.slop
            || abs(delta.y) > Self.slop

        if exceededSlop {
            state = .draggedBeyondSlop
            return canPreview ? .cancelLongPress : nil
        }
        return nil
    }

    @discardableResult
    public mutating func dragged(deltaX: CGFloat, deltaY: CGFloat) -> Action? {
        dragged(delta: CGPoint(x: deltaX, y: deltaY))
    }

    @discardableResult
    public mutating func longPressFired() -> Action? {
        guard case .pressing(true) = state else { return nil }
        state = .longPressFired
        return .fireLongPress
    }

    @discardableResult
    public mutating func up(insideBounds: Bool) -> Action? {
        let previousState = state
        state = .idle
        accumulatedDelta = .zero

        if case .pressing = previousState, insideBounds {
            return .fireTap
        }
        return nil
    }

    @discardableResult
    public mutating func cancel() -> Action? {
        let previousState = state
        state = .idle
        accumulatedDelta = .zero

        if case .pressing(true) = previousState {
            return .cancelLongPress
        }
        return nil
    }
}
