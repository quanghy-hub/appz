import AppKit
import Carbon

@MainActor
public class HotKeyManager {
    public static let shared = HotKeyManager()

    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private var callbacks: [UInt32: () -> Void] = [:]

    private init() {}

    public func register(id: UInt32, shortcut: AppShortcut, callback: @escaping () -> Void) -> Bool {
        unregister(id: id)
        callbacks[id] = callback

        if eventHandlerRef == nil, !installHandler() {
            callbacks[id] = nil
            return false
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x545A_484B), id: id)
        var hotKeyRef: EventHotKeyRef?
        let registerStatus = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        guard registerStatus == noErr, let hotKeyRef else {
            print("Failed to register HotKey \(id): \(registerStatus)")
            callbacks[id] = nil
            return false
        }

        hotKeyRefs[id] = hotKeyRef
        return true
    }

    public func unregister(id: UInt32) {
        if let hotKeyRef = hotKeyRefs[id] {
            UnregisterEventHotKey(hotKeyRef)
            hotKeyRefs[id] = nil
        }
        callbacks[id] = nil
    }

    public func unregisterAll() {
        for id in Array(hotKeyRefs.keys) {
            unregister(id: id)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func installHandler() -> Bool {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handler: @convention(c) (EventHandlerCallRef?, EventRef?, UnsafeMutableRawPointer?) -> OSStatus = { _, event, userData -> OSStatus in
            guard let event,
                  let userData
            else {
                return noErr
            }

            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )

            guard status == noErr else { return noErr }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()

            DispatchQueue.main.async {
                manager.callbacks[hotKeyID.id]?()
            }
            return noErr
        }

        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventType,
            selfPointer,
            &eventHandlerRef
        )

        guard installStatus == noErr else {
            print("Failed to install event handler: \(installStatus)")
            return false
        }

        return true
    }
}
