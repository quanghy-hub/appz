import AppzHotKey
import Foundation

public struct WindowManagementAction: ActionExecutable {
    public let definition: ActionDefinition
    private let arrangement: WindowArrangement?
    private let axButton: String?
    private let fallbackShortcut: AppzShortcut?

    public init(
        id: String,
        name: String,
        detail: String? = nil,
        arrangement: WindowArrangement? = nil,
        axButton: String? = nil,
        fallbackShortcut: AppzShortcut? = nil
    ) {
        definition = ActionDefinition(
            id: id,
            name: name,
            category: .windowControl,
            kind: arrangement != nil ? .systemControl : .shortcut,
            defaultShortcut: fallbackShortcut,
            detail: detail,
            requiresAccessibility: true
        )
        self.arrangement = arrangement
        self.axButton = axButton
        self.fallbackShortcut = fallbackShortcut
    }

    public func execute(with context: ActionContext) -> Bool {
        if let axButton {
            if context.clickFrontmostWindowButton(axButton) {
                context.log("ActionExecutable successfully performed \(axButton) using AX UI API")
                return true
            }
            context.log("ActionExecutable failed AX button \(axButton), falling back to shortcut if any")
        }

        if let arrangement {
            context.arrangeFrontWindow(arrangement)
            return true
        }

        if let fallbackShortcut {
            context.runShortcut(fallbackShortcut)
            return true
        }

        return false
    }
}

public let defaultWindowManagementActions: [any ActionExecutable] = [
    WindowManagementAction(
        id: "minimize_window",
        name: "Minimize Window",
        axButton: "AXMinimizeButton",
        fallbackShortcut: AppzShortcut.tapMouse(modifiers: [.command], keyCode: 46, keyLabel: "M")
    ),
    WindowManagementAction(
        id: "toggle_full_screen",
        name: "Toggle Full Screen",
        axButton: "AXFullScreenButton",
        fallbackShortcut: AppzShortcut.tapMouse(modifiers: [.control, .command], keyCode: 3, keyLabel: "F")
    ),
    WindowManagementAction(
        id: "close_window",
        name: "Close Window",
        axButton: "AXCloseButton",
        fallbackShortcut: AppzShortcut.tapMouse(modifiers: [.command], keyCode: 13, keyLabel: "W")
    ),
    WindowManagementAction(
        id: "hide_app",
        name: "Hide App",
        fallbackShortcut: AppzShortcut.tapMouse(modifiers: [.command], keyCode: 4, keyLabel: "H")
    ),
    WindowManagementAction(
        id: "hide_others",
        name: "Hide Others",
        fallbackShortcut: AppzShortcut.tapMouse(modifiers: [.command, .option], keyCode: 4, keyLabel: "H")
    ),
    WindowManagementAction(
        id: "cycle_windows",
        name: "Cycle Through Windows",
        fallbackShortcut: AppzShortcut.tapMouse(modifiers: [.command], keyCode: 50, keyLabel: "`")
    ),
    WindowManagementAction(
        id: "window_left_half",
        name: "Arrange Window Left Half",
        detail: "Move and resize the front window to the left half of the current screen.",
        arrangement: .leftHalf
    ),
    WindowManagementAction(
        id: "window_right_half",
        name: "Arrange Window Right Half",
        detail: "Move and resize the front window to the right half of the current screen.",
        arrangement: .rightHalf
    ),
    WindowManagementAction(
        id: "window_top_half",
        name: "Arrange Window Top Half",
        detail: "Move and resize the front window to the top half of the current screen.",
        arrangement: .topHalf
    ),
    WindowManagementAction(
        id: "window_bottom_half",
        name: "Arrange Window Bottom Half",
        detail: "Move and resize the front window to the bottom half of the current screen.",
        arrangement: .bottomHalf
    ),
    WindowManagementAction(
        id: "window_maximize",
        name: "Arrange Window Maximize",
        detail: "Resize the front window to fill the visible screen.",
        arrangement: .maximize
    ),
    WindowManagementAction(
        id: "window_center",
        name: "Arrange Window Center",
        detail: "Center the front window without changing its size.",
        arrangement: .center
    ),
    WindowManagementAction(
        id: "window_resize_larger",
        name: "Resize Window Larger",
        detail: "Grow the front window around its center.",
        arrangement: .resizeLarger
    ),
    WindowManagementAction(
        id: "window_resize_smaller",
        name: "Resize Window Smaller",
        detail: "Shrink the front window around its center.",
        arrangement: .resizeSmaller
    )
]
