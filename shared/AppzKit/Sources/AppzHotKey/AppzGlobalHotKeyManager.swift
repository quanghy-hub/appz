import AppKit
import Carbon
import Foundation

/// Trình quản lý đăng ký phím tắt toàn cục hệ thống (Global HotKey) sử dụng Carbon Event Manager.
/// Đây là phương thức chuẩn, nhẹ nhất trên macOS, không polling và không gây tốn pin.
@MainActor
public final class AppzGlobalHotKeyManager {
    public static let shared = AppzGlobalHotKeyManager()

    private var registeredHotKeys: [UInt32: RegisteredHotKey] = [:]
    private var nextHotKeyID: UInt32 = 1
    private var eventHandlerInstalled = false
    private var eventHandlerRef: EventHandlerRef?

    private struct RegisteredHotKey {
        let id: UInt32
        let shortcut: AppzShortcut
        let carbonRef: EventHotKeyRef
        let action: () -> Void
    }

    public init() {}

    isolated deinit {
        // Unregister all hotkeys
        for item in registeredHotKeys.values {
            UnregisterEventHotKey(item.carbonRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    /// Đăng ký một phím tắt toàn cục với hành động thực thi
    @discardableResult
    public func register(shortcut: AppzShortcut, action: @escaping () -> Void) -> UInt32? {
        installCarbonHandlerIfNeeded()

        let hotKeyID = nextHotKeyID
        nextHotKeyID += 1

        let eventHotKeyID = EventHotKeyID(
            signature: OSType(0x41505A4B), // 'APZK'
            id: hotKeyID
        )

        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode),
            shortcut.carbonModifiers,
            eventHotKeyID,
            GetEventDispatcherTarget(),
            0,
            &hotKeyRef
        )

        guard status == noErr, let ref = hotKeyRef else {
            return nil
        }

        registeredHotKeys[hotKeyID] = RegisteredHotKey(
            id: hotKeyID,
            shortcut: shortcut,
            carbonRef: ref,
            action: action
        )

        return hotKeyID
    }

    /// Hủy đăng ký một phím tắt qua ID
    public func unregister(id: UInt32) {
        guard let item = registeredHotKeys.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(item.carbonRef)
    }

    /// Hủy tất cả các phím tắt đã đăng ký
    public func unregisterAll() {
        for item in registeredHotKeys.values {
            UnregisterEventHotKey(item.carbonRef)
        }
        registeredHotKeys.removeAll()
    }

    private func installCarbonHandlerIfNeeded() {
        guard !eventHandlerInstalled else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: OSType(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, inEvent, _ in
            guard let inEvent else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                inEvent,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if status == noErr {
                Task { @MainActor in
                    AppzGlobalHotKeyManager.shared.dispatchHotKey(id: hotKeyID.id)
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetEventDispatcherTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )

        eventHandlerInstalled = true
    }

    fileprivate func dispatchHotKey(id: UInt32) {
        if let item = registeredHotKeys[id] {
            item.action()
        }
    }
}
