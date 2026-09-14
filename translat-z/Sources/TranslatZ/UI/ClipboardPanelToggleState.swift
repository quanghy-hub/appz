enum ClipboardPanelToggleAction: Equatable {
    case show
    case hide
}

struct ClipboardPanelToggleState {
    private(set) var isTransitioning = false

    mutating func beginToggle(isVisible: Bool) -> ClipboardPanelToggleAction? {
        guard !isTransitioning else { return nil }

        isTransitioning = true
        return isVisible ? .hide : .show
    }

    mutating func finish() {
        isTransitioning = false
    }
}
