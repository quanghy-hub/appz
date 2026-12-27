import AppKit
import AppzClipboard
import AppzUI

struct AppMenuActions {
    let translate: Selector
    let clipboardHistory: Selector
    /// Dictation toggle; `nil` (the default) omits the menu item entirely,
    /// so existing memberwise initializers keep compiling and producing the
    /// same menu as before.
    let toggleDictation: (() -> Void)?
    #if DEBUG
        let uiDebugCapture: Selector
    #endif
    let recordWindow: Selector
    let permissions: Selector
    let settings: Selector
    let quit: Selector

    // Explicit init (memberwise would exclude the defaulted `toggleDictation`):
    // existing call sites omit it and get no Dictation menu item.
    #if DEBUG
        init(
            translate: Selector,
            clipboardHistory: Selector,
            toggleDictation: (() -> Void)? = nil,
            uiDebugCapture: Selector,
            recordWindow: Selector,
            permissions: Selector,
            settings: Selector,
            quit: Selector
        ) {
            self.translate = translate
            self.clipboardHistory = clipboardHistory
            self.toggleDictation = toggleDictation
            self.uiDebugCapture = uiDebugCapture
            self.recordWindow = recordWindow
            self.permissions = permissions
            self.settings = settings
            self.quit = quit
        }
    #else
        init(
            translate: Selector,
            clipboardHistory: Selector,
            toggleDictation: (() -> Void)? = nil,
            recordWindow: Selector,
            permissions: Selector,
            settings: Selector,
            quit: Selector
        ) {
            self.translate = translate
            self.clipboardHistory = clipboardHistory
            self.toggleDictation = toggleDictation
            self.recordWindow = recordWindow
            self.permissions = permissions
            self.settings = settings
            self.quit = quit
        }
    #endif
}

enum AppMenuBuilder {
    static func makeMenu(target: AnyObject, actions: AppMenuActions) -> NSMenu {
        let menu = NSMenu()
        menu.minimumWidth = AppzPanelMetrics.statusMenuMinimumWidth

        addItem(title: L10n.string("menu.quickTranslate"), action: actions.translate, target: target, to: menu)
        addItem(title: L10n.string("menu.clipz"), action: actions.clipboardHistory, target: target, to: menu)
        if let toggleDictation = actions.toggleDictation {
            addClosureItem(title: L10n.string("settings.tab.dictation"), handler: toggleDictation, to: menu)
        }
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

    private static func addClosureItem(title: String, handler: @escaping () -> Void, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: #selector(MenuClosureTarget.invoke), keyEquivalent: "")
        let closureTarget = MenuClosureTarget(handler: handler)
        item.target = closureTarget
        // `target` is weak: retain the box via `representedObject` so the closure lives as long as the menu item.
        item.representedObject = closureTarget
        menu.addItem(item)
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

/// Retaining target that lets an `NSMenuItem` invoke a closure instead of a selector on the app delegate.
private final class MenuClosureTarget: NSObject {
    private let handler: () -> Void

    init(handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func invoke() {
        handler()
    }
}
