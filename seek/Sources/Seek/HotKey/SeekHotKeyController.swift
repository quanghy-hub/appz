import AppzHotKey
import Foundation

@MainActor
final class SeekHotKeyController {
    private let onTrigger: @MainActor () -> Void
    private var currentID: UInt32?
    private var current: AppzShortcut?
    private(set) var lastError: String?

    init(onTrigger: @escaping @MainActor () -> Void) {
        self.onTrigger = onTrigger
    }

    @discardableResult
    func apply(_ shortcut: AppzShortcut?) -> Bool {
        guard let shortcut else {
            unregisterCurrent()
            lastError = nil
            return true
        }

        guard shortcut.isValidGlobalHotKey else {
            lastError = "Phím tắt cần một phím thường kèm ít nhất một phím bổ trợ (⌘ ⌥ ⌃ ⇧)."
            return false
        }

        if shortcut == current, currentID != nil {
            return true
        }

        let previous = current
        unregisterCurrent()

        if let id = register(shortcut) {
            currentID = id
            current = shortcut
            lastError = nil
            return true
        }

        if let previous, let id = register(previous) {
            currentID = id
            current = previous
        }
        lastError = "Không đăng ký được \(shortcut.displayString) — có thể ứng dụng khác đang dùng."
        return false
    }

    private func register(_ shortcut: AppzShortcut) -> UInt32? {
        AppzGlobalHotKeyManager.shared.register(shortcut: shortcut) { [onTrigger] in
            onTrigger()
        }
    }

    private func unregisterCurrent() {
        if let currentID {
            AppzGlobalHotKeyManager.shared.unregister(id: currentID)
        }
        currentID = nil
        current = nil
    }
}
