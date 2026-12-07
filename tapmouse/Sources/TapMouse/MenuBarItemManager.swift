import AppKit
import AppzUI

@MainActor
final class MenuBarItemManager {
    private weak var target: AppDelegate?
    var statusItem: AppzStatusItem?
    private var permissionMenuItem: NSMenuItem?

    init(target: AppDelegate) {
        self.target = target
    }

    func configureMenuBar() -> [NSMenuItem] {
        guard let target else { return [] }
        var pauseMenuItems: [NSMenuItem] = []

        let statusItem = AppzStatusItem()
        if let button = statusItem.button {
            button.title = ""
            button.image = Self.menuBarMouseIcon()
            button.toolTip = "TapMouse"
            button.setAccessibilityLabel("TapMouse")
        }

        let menu = NSMenu()
        menu.minimumWidth = AppzPanelMetrics.standardPopupWidth
        menu.addItem(configuredMenuItem(title: "Cài đặt...", action: #selector(AppDelegate.showSettings), keyEquivalent: ",", target: target))
        let permissionItem = configuredMenuItem(
            title: "Thiết lập quyền...",
            action: #selector(AppDelegate.showPermissionsWindow),
            keyEquivalent: "",
            target: target
        )
        menu.addItem(permissionItem)
        self.permissionMenuItem = permissionItem
        let pauseItem = NSMenuItem(title: "Tạm dừng", action: #selector(AppDelegate.togglePause), keyEquivalent: "p")
        pauseItem.target = target
        pauseItem.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        menu.addItem(configuredMenuItem(title: "Thoát TapMouse", action: #selector(AppDelegate.quit), keyEquivalent: "q", target: target))
        statusItem.setMenu(menu)
        pauseMenuItems.append(pauseItem)
        self.statusItem = statusItem

        return pauseMenuItems
    }

    func updatePausedState(isPaused: Bool, pauseMenuItems: [NSMenuItem]) {
        pauseMenuItems.forEach { $0.title = isPaused ? "Tiếp tục" : "Tạm dừng" }
        statusItem?.setToolTip(isPaused ? "TapMouse đang tạm dừng" : "TapMouse")
        statusItem?.button?.setAccessibilityLabel(isPaused ? "TapMouse, đã tạm dừng" : "TapMouse")
        statusItem?.setAppearsDisabled(isPaused)
    }

    func updatePermissionState(isGranted: Bool) {
        permissionMenuItem?.title = isGranted ? "Quyền: Đã cấp ✓" : "⚠️ Cấp quyền..."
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

    private static func menuBarMouseIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18))
        image.lockFocus()

        NSColor.labelColor.setStroke()
        NSColor.labelColor.setFill()

        let body = NSBezierPath(roundedRect: NSRect(x: 5.5, y: 2.0, width: 7.0, height: 14.0), xRadius: 3.5, yRadius: 3.5)
        body.lineWidth = 1.6
        body.stroke()

        let divider = NSBezierPath()
        divider.move(to: NSPoint(x: 9.0, y: 11.7))
        divider.line(to: NSPoint(x: 9.0, y: 14.1))
        divider.lineWidth = 1.3
        divider.lineCapStyle = .round
        divider.stroke()

        let wheel = NSBezierPath(roundedRect: NSRect(x: 8.25, y: 8.4, width: 1.5, height: 2.5), xRadius: 0.75, yRadius: 0.75)
        wheel.fill()

        image.unlockFocus()
        image.isTemplate = true
        return image
    }
}
