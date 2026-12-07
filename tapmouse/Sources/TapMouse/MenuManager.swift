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
        menu.addItem(configuredMenuItem(title: "Cài đặt...", action: #selector(AppDelegate.showSettings), keyEquivalent: ",", target: target))
        menu.addItem(configuredMenuItem(
            title: "Thiết lập quyền...",
            action: #selector(AppDelegate.showPermissionsWindow),
            keyEquivalent: "",
            target: target
        ))
        let pauseItem = configuredMenuItem(
            title: "Tạm dừng",
            action: #selector(AppDelegate.togglePause),
            keyEquivalent: "p",
            modifiers: [.command, .shift],
            target: target
        )
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        menu.addItem(configuredMenuItem(title: "Thoát TapMouse", action: #selector(AppDelegate.quit), keyEquivalent: "q", target: target))
        return (menu, pauseItem)
    }

    private func makeWindowMenu(target: AppDelegate) -> NSMenu {
        let menu = NSMenu(title: "Cửa sổ")
        menu.addItem(configuredMenuItem(title: "Hiện Cài đặt", action: #selector(AppDelegate.showSettings), keyEquivalent: "0", target: target))
        menu.addItem(.separator())
        menu.addItem(configuredMenuItem(
            title: "Đóng Cài đặt",
            action: #selector(AppDelegate.closeSettingsWindow),
            keyEquivalent: "w",
            target: target
        ))
        menu.addItem(configuredMenuItem(
            title: "Thu nhỏ Cài đặt",
            action: #selector(AppDelegate.minimizeSettingsWindow),
            keyEquivalent: "m",
            target: target
        ))
        menu.addItem(configuredMenuItem(
            title: "Phóng to Cài đặt",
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
                title: "Di chuyển Cài đặt sang trái",
                action: #selector(AppDelegate.arrangeSettingsLeft),
                keyEquivalent: Self.functionKey(NSLeftArrowFunctionKey)
            ),
            Arrangement(
                title: "Di chuyển Cài đặt sang phải",
                action: #selector(AppDelegate.arrangeSettingsRight),
                keyEquivalent: Self.functionKey(NSRightArrowFunctionKey)
            ),
            Arrangement(
                title: "Di chuyển Cài đặt lên trên",
                action: #selector(AppDelegate.arrangeSettingsTop),
                keyEquivalent: Self.functionKey(NSUpArrowFunctionKey)
            ),
            Arrangement(
                title: "Di chuyển Cài đặt xuống dưới",
                action: #selector(AppDelegate.arrangeSettingsBottom),
                keyEquivalent: Self.functionKey(NSDownArrowFunctionKey)
            ),
            Arrangement(title: "Tối đa hoá Cài đặt", action: #selector(AppDelegate.arrangeSettingsMaximize), keyEquivalent: "\r"),
            Arrangement(title: "Căn giữa Cài đặt", action: #selector(AppDelegate.arrangeSettingsCenter), keyEquivalent: "c"),
            Arrangement(title: "Phóng lớn Cài đặt", action: #selector(AppDelegate.arrangeSettingsLarger), keyEquivalent: "="),
            Arrangement(title: "Thu nhỏ Cài đặt", action: #selector(AppDelegate.arrangeSettingsSmaller), keyEquivalent: "-")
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
