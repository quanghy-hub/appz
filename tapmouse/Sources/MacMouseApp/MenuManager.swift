import AppKit

@MainActor
final class MenuManager {
    private weak var target: AppDelegate?

    init(target: AppDelegate) {
        self.target = target
    }

    func configureApplicationMenu() -> [NSMenuItem] {
        guard let target else { return [] }
        var pauseMenuItems: [NSMenuItem] = []

        let mainMenu = NSMenu(title: "TapMouse")

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu(title: "TapMouse")
        appMenu.addItem(configuredMenuItem(title: "Settings...", action: #selector(AppDelegate.showSettings), keyEquivalent: ",", target: target))
        appMenu.addItem(configuredMenuItem(title: "Permissions Setup...", action: #selector(AppDelegate.showPermissionsWindow), keyEquivalent: "", target: target))
        let pauseItem = configuredMenuItem(title: "Pause", action: #selector(AppDelegate.togglePause), keyEquivalent: "p", modifiers: [.command, .shift], target: target)
        appMenu.addItem(pauseItem)
        appMenu.addItem(.separator())
        appMenu.addItem(configuredMenuItem(title: "Quit TapMouse", action: #selector(AppDelegate.quit), keyEquivalent: "q", target: target))
        appMenuItem.submenu = appMenu

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(configuredMenuItem(title: "Show Settings", action: #selector(AppDelegate.showSettings), keyEquivalent: "0", target: target))
        windowMenu.addItem(.separator())
        windowMenu.addItem(configuredMenuItem(title: "Close Settings", action: #selector(AppDelegate.closeSettingsWindow), keyEquivalent: "w", target: target))
        windowMenu.addItem(configuredMenuItem(title: "Minimize Settings", action: #selector(AppDelegate.minimizeSettingsWindow), keyEquivalent: "m", target: target))
        windowMenu.addItem(configuredMenuItem(title: "Zoom Settings", action: #selector(AppDelegate.zoomSettingsWindow), keyEquivalent: "f", modifiers: [.control, .command], target: target))
        windowMenu.addItem(.separator())
        windowMenu.addItem(configuredMenuItem(
            title: "Move Settings Left",
            action: #selector(AppDelegate.arrangeSettingsLeft),
            keyEquivalent: Self.functionKey(NSLeftArrowFunctionKey),
            modifiers: [.command, .option],
            target: target
        ))
        windowMenu.addItem(configuredMenuItem(
            title: "Move Settings Right",
            action: #selector(AppDelegate.arrangeSettingsRight),
            keyEquivalent: Self.functionKey(NSRightArrowFunctionKey),
            modifiers: [.command, .option],
            target: target
        ))
        windowMenu.addItem(configuredMenuItem(
            title: "Move Settings Top",
            action: #selector(AppDelegate.arrangeSettingsTop),
            keyEquivalent: Self.functionKey(NSUpArrowFunctionKey),
            modifiers: [.command, .option],
            target: target
        ))
        windowMenu.addItem(configuredMenuItem(
            title: "Move Settings Bottom",
            action: #selector(AppDelegate.arrangeSettingsBottom),
            keyEquivalent: Self.functionKey(NSDownArrowFunctionKey),
            modifiers: [.command, .option],
            target: target
        ))
        windowMenu.addItem(configuredMenuItem(title: "Maximize Settings", action: #selector(AppDelegate.arrangeSettingsMaximize), keyEquivalent: "\r", modifiers: [.command, .option], target: target))
        windowMenu.addItem(configuredMenuItem(title: "Center Settings", action: #selector(AppDelegate.arrangeSettingsCenter), keyEquivalent: "c", modifiers: [.command, .option], target: target))
        windowMenu.addItem(configuredMenuItem(title: "Make Settings Larger", action: #selector(AppDelegate.arrangeSettingsLarger), keyEquivalent: "=", modifiers: [.command, .option], target: target))
        windowMenu.addItem(configuredMenuItem(
            title: "Make Settings Smaller",
            action: #selector(AppDelegate.arrangeSettingsSmaller),
            keyEquivalent: "-",
            modifiers: [.command, .option],
            target: target
        ))
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
        pauseMenuItems.append(pauseItem)

        return pauseMenuItems
    }

    private func configuredMenuItem(
        title: String,
        action: Selector,
        keyEquivalent: String,
        modifiers: NSEvent.ModifierFlags = [.command],
        target: AnyObject
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = target
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    private static func functionKey(_ value: Int) -> String {
        guard let scalar = UnicodeScalar(value) else { return "" }
        return String(scalar)
    }
}
