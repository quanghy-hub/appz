import AppzHotKey
import Foundation

@MainActor
final class SeekHotKeyController {
    // MARK: - Injectable registrar (live default uses AppzGlobalHotKeyManager)

    typealias Registrar = @MainActor (_ shortcut: AppzShortcut, _ action: @escaping () -> Void) -> UInt32?
    typealias Unregistrar = @MainActor (_ id: UInt32) -> Void

    static let liveRegistrar: Registrar = { shortcut, action in
        AppzGlobalHotKeyManager.shared.register(shortcut: shortcut, action: action)
    }

    static let liveUnregistrar: Unregistrar = { id in
        AppzGlobalHotKeyManager.shared.unregister(id: id)
    }

    // MARK: - State

    private let onTrigger: @MainActor () -> Void
    private let registrar: Registrar
    private let unregistrar: Unregistrar
    private var currentID: UInt32?
    private(set) var current: AppzShortcut?
    private(set) var lastError: String?

    // MARK: - Init

    init(
        onTrigger: @escaping @MainActor () -> Void,
        registrar: @escaping Registrar = SeekHotKeyController.liveRegistrar,
        unregistrar: @escaping Unregistrar = SeekHotKeyController.liveUnregistrar
    ) {
        self.onTrigger = onTrigger
        self.registrar = registrar
        self.unregistrar = unregistrar
    }

    // MARK: - Apply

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

    // MARK: - Private helpers

    private func register(_ shortcut: AppzShortcut) -> UInt32? {
        registrar(shortcut) { [onTrigger] in onTrigger() }
    }

    private func unregisterCurrent() {
        if let id = currentID {
            unregistrar(id)
        }
        currentID = nil
        current = nil
    }
}
