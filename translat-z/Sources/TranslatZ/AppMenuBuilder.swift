import AppKit

struct AppMenuActions {
    let translate: Selector
    let actionPalette: Selector
    let clipboardHistory: Selector
    let uiDebugCapture: Selector
    let recordWindow: Selector
    let permissions: Selector
    let settings: Selector
    let quit: Selector
}

enum AppMenuBuilder {
    static func makeMenu(target: AnyObject, actions: AppMenuActions) -> NSMenu {
        let menu = NSMenu()

        addItem(title: "Quick Translate", action: actions.translate, target: target, to: menu)
        addItem(title: "Action Panel", action: actions.actionPalette, target: target, to: menu)
        addItem(title: "Clipz", action: actions.clipboardHistory, target: target, to: menu)
        addItem(title: UIDebugCaptureSource.region.menuTitle, action: actions.uiDebugCapture, target: target, to: menu)
        addItem(title: "Record Window", action: actions.recordWindow, target: target, to: menu)
        addItem(title: "Permissions...", action: actions.permissions, target: target, to: menu)
        addItem(title: "Settings...", action: actions.settings, target: target, to: menu)
        menu.addItem(NSMenuItem.separator())
        addItem(title: "Quit", action: actions.quit, target: target, keyEquivalent: "q", to: menu)

        return menu
    }

    private static func addItem(
        title: String,
        action: Selector,
        target: AnyObject,
        keyEquivalent: String = "",
        to menu: NSMenu
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = target
        menu.addItem(item)
    }
}
