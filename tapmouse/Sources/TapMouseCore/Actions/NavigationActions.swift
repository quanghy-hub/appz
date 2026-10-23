import Foundation

public struct ScrollAction: ActionExecutable {
    public let definition: ActionDefinition
    private let direction: Int32

    public init(
        id: String,
        name: String,
        detail: String,
        direction: Int32
    ) {
        definition = ActionDefinition(
            id: id,
            name: name,
            category: .navigation,
            kind: .systemControl,
            defaultShortcut: nil,
            detail: detail,
            requiresAccessibility: true
        )
        self.direction = direction
    }

    public func execute(with context: ActionContext) -> Bool {
        context.postHorizontalScroll(direction: direction, label: definition.name)
        return true
    }
}

public let defaultNavigationActions: [any ActionExecutable] = [
    PredefinedShortcutAction(id: "page_up", name: "Page Up", category: .navigation, modifiers: [], keyCode: 116, keyLabel: "Page Up"),
    PredefinedShortcutAction(id: "page_down", name: "Page Down", category: .navigation, modifiers: [], keyCode: 121, keyLabel: "Page Down"),
    PredefinedShortcutAction(id: "home", name: "Home", category: .navigation, modifiers: [], keyCode: 115, keyLabel: "Home"),
    PredefinedShortcutAction(id: "end", name: "End", category: .navigation, modifiers: [], keyCode: 119, keyLabel: "End"),
    PredefinedShortcutAction(
        id: "scroll_top",
        name: "Scroll to Top",
        category: .navigation,
        modifiers: [.command, .function],
        keyCode: 126,
        keyLabel: "Up"
    ),
    PredefinedShortcutAction(
        id: "scroll_bottom",
        name: "Scroll to Bottom",
        category: .navigation,
        modifiers: [.command, .function],
        keyCode: 125,
        keyLabel: "Down"
    ),
    ScrollAction(id: "scroll_left", name: "Scroll Left", detail: "Post a horizontal scroll event to the active app.", direction: -1),
    ScrollAction(id: "scroll_right", name: "Scroll Right", detail: "Post a horizontal scroll event to the active app.", direction: 1)
]
