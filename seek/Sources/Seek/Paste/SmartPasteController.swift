import AppKit
import AppzHotKey

/// Bật/tắt event tap của SmartPaste. Cần quyền Trợ năng: chưa có thì mở cửa sổ cấp quyền chung của Appz,
/// AppDelegate bật lại khi quyền được cấp (`PermissionManager.onAccessibilityGranted`).
@MainActor
final class SmartPasteController {
    private let permissionManager: PermissionManager
    private var tap: AppzHighPriorityEventTap?

    init(permissionManager: PermissionManager) {
        self.permissionManager = permissionManager
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled else {
            tap?.stop()
            tap = nil
            return
        }
        guard tap == nil else { return }
        guard permissionManager.isAccessibilityGranted else {
            permissionManager.showPermissionsWindow()
            return
        }
        installTap()
    }

    private func installTap() {
        let tap = AppzHighPriorityEventTap { type, keyCode, modifiers, _ in
            guard SmartPasteRule.isCommandV(type: type, keyCode: keyCode, modifiers: modifiers) else { return false }
            return MainActor.assumeIsolated { Self.remapIfImageOnly() }
        }
        tap.start()
        self.tap = tap
    }

    /// Trả về `true` khi đã nuốt ⌘V và gửi ⌃V thay thế.
    private static func remapIfImageOnly() -> Bool {
        guard SmartPasteRule.isTerminal(NSWorkspace.shared.frontmostApplication?.bundleIdentifier) else { return false }
        let pasteboard = NSPasteboard.general
        guard SmartPasteRule.shouldSendControlV(
            clipboardHasText: pasteboard.string(forType: .string) != nil,
            clipboardHasImage: NSImage.canInit(with: pasteboard)
        ) else { return false }
        postControlV()
        return true
    }

    private static func postControlV() {
        let source = CGEventSource(stateID: .privateState)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(SmartPasteRule.keyCodeV), keyDown: keyDown)
            event?.flags = .maskControl
            event?.post(tap: .cgSessionEventTap)
        }
    }
}
