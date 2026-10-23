import AppKit

@MainActor
final class MenuManager {
    private weak var target: AppDelegate?

    init(target: AppDelegate) {
        self.target = target
    }

    func configureApplicationMenu() -> [NSMenuItem] {
        guard let target else { return [] }

        let mainMenu = NSMenu(title: "TapMouse")
        let (appMenu, pauseItem) = makeAppMenu(target: target)
        let windowMenu = makeWindowMenu(target: target)
        for submenu in [appMenu, windowMenu] {
            let item = NSMenuItem()
            mainMenu.addItem(item)
            item.submenu = submenu
        }

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
        return [pauseItem]
    }

    private func makeAppMenu(target: AppDelegate) -> (menu: NSMenu, pauseItem: NSMenuItem) {
        let menu = NSMenu(title: "TapMouse")
        menu.addItem(configuredMenuItem(title: "Settings...", action: #selector(AppDelegate.showSettings), keyEquivalent: ",", target: target))
        menu.addItem(configuredMenuItem(
            title: "Permissions Setup...",
            action: #selector(AppDelegate.showPermissionsWindow),
            keyEquivalent: "",
            target: target
        ))
        let pauseItem = configuredMenuItem(
            title: "Pause",
            action: #selector(AppDelegate.togglePause),
            keyEquivalent: "p",
            modifiers: [.command, .shift],
            target: target
        )
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        menu.addItem(configuredMenuItem(title: "Quit TapMouse", action: #selector(AppDelegate.quit), keyEquivalent: "q", target: target))
        return (menu, pauseItem)
    }

    private func makeWindowMenu(target: AppDelegate) -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(configuredMenuItem(title: "Show Settings", action: #selector(AppDelegate.showSettings), keyEquivalent: "0", target: target))
        menu.addItem(.separator())
        menu.addItem(configuredMenuItem(
            title: "Close Settings",
            action: #selector(AppDelegate.closeSettingsWindow),
            keyEquivalent: "w",
            target: target
        ))
        menu.addItem(configuredMenuItem(
            title: "Minimize Settings",
            action: #selector(AppDelegate.minimizeSettingsWindow),
            keyEquivalent: "m",
            target: target
        ))
        menu.addItem(configuredMenuItem(
            title: "Zoom Settings",
            action: #selector(AppDelegate.zoomSettingsWindow),
            keyEquivalent: "f",
            modifiers: [.control, .command],
            target: target
        ))
        menu.addItem(.separator())

        // Sắp xếp cửa sổ Settings, cùng tổ hợp ⌥⌘.
        struct Arrangement {
            let title: String
            let action: Selector
            let keyEquivalent: String
        }
        let arrangements = [
            Arrangement(
                title: "Move Settings Left",
                action: #selector(AppDelegate.arrangeSettingsLeft),
                keyEquivalent: Self.functionKey(NSLeftArrowFunctionKey)
            ),
            Arrangement(
                title: "Move Settings Right",
                action: #selector(AppDelegate.arrangeSettingsRight),
                keyEquivalent: Self.functionKey(NSRightArrowFunctionKey)
            ),
            Arrangement(
                title: "Move Settings Top",
                action: #selector(AppDelegate.arrangeSettingsTop),
                keyEquivalent: Self.functionKey(NSUpArrowFunctionKey)
            ),
            Arrangement(
                title: "Move Settings Bottom",
                action: #selector(AppDelegate.arrangeSettingsBottom),
                keyEquivalent: Self.functionKey(NSDownArrowFunctionKey)
            ),
            Arrangement(title: "Maximize Settings", action: #selector(AppDelegate.arrangeSettingsMaximize), keyEquivalent: "\r"),
            Arrangement(title: "Center Settings", action: #selector(AppDelegate.arrangeSettingsCenter), keyEquivalent: "c"),
            Arrangement(title: "Make Settings Larger", action: #selector(AppDelegate.arrangeSettingsLarger), keyEquivalent: "="),
            Arrangement(title: "Make Settings Smaller", action: #selector(AppDelegate.arrangeSettingsSmaller), keyEquivalent: "-")
        ]
        for arrangement in arrangements {
            menu.addItem(configuredMenuItem(
                title: arrangement.title,
                action: arrangement.action,
                keyEquivalent: arrangement.keyEquivalent,
                modifiers: [.command, .option],
                target: target
            ))
        }
        return menu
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
