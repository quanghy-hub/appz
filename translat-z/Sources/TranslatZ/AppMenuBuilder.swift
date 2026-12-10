import AppKit
import AppzClipboard
import AppzUI

struct AppMenuActions {
    let translate: Selector
    let actionPalette: Selector
    let clipboardHistory: Selector
    #if DEBUG
        let uiDebugCapture: Selector
    #endif
    let recordWindow: Selector
    let permissions: Selector
    let settings: Selector
    let quit: Selector
}

enum AppMenuBuilder {
    static func makeMenu(target: AnyObject, actions: AppMenuActions) -> NSMenu {
        let menu = NSMenu()
        menu.minimumWidth = AppzPanelMetrics.statusMenuMinimumWidth

        addItem(title: L10n.string("menu.quickTranslate"), action: actions.translate, target: target, to: menu)
        addItem(title: L10n.string("menu.actionPanel"), action: actions.actionPalette, target: target, to: menu)
        addItem(title: L10n.string("menu.clipz"), action: actions.clipboardHistory, target: target, to: menu)
        #if DEBUG
            // Developer tooling: the AI UI debug menu titles intentionally stay untranslated.
            addItem(title: UIDebugCaptureSource.region.menuTitle, action: actions.uiDebugCapture, target: target, to: menu)
        #endif
        addItem(title: L10n.string("menu.recordWindow"), action: actions.recordWindow, target: target, to: menu)
        addItem(title: L10n.string("menu.permissions"), action: actions.permissions, target: target, to: menu)
        addItem(title: L10n.string("menu.settings"), action: actions.settings, target: target, to: menu)
        menu.addItem(NSMenuItem.separator())
        addItem(title: L10n.string("menu.quit"), action: actions.quit, target: target, keyEquivalent: "q", to: menu)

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
