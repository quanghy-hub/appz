public enum ClipboardPanelToggleAction: Equatable {
    case show
    case hide
}

public struct ClipboardPanelToggleState {
    public private(set) var isTransitioning = false

    public init() {}

    public mutating func beginToggle(isVisible: Bool) -> ClipboardPanelToggleAction? {
        guard !isTransitioning else { return nil }

        isTransitioning = true
        return isVisible ? .hide : .show
    }

    public mutating func finish() {
        isTransitioning = false
    }
}
