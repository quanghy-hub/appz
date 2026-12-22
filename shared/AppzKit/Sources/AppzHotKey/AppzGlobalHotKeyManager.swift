import AppKit
import Carbon
import Foundation
import os

/// Lớp mỏng bọc các primitive của Carbon Event Manager để `AppzGlobalHotKeyManager` test được
/// mà không cần event dispatcher thật.
@MainActor
protocol CarbonHotKeyPort: AnyObject {
    /// Cài handler cho sự kiện `kEventHotKeyPressed`, gắn `refcon` để callback biết manager sở hữu.
    /// Trả về `false` khi OS từ chối (status != noErr).
    func installEventHandler(refcon: UnsafeMutableRawPointer) -> Bool
    /// Đăng ký một hotkey; trả về nil khi OS từ chối.
    func registerHotKey(id: UInt32, signature: OSType, shortcut: AppzShortcut) -> CarbonHotKeyToken?
    func unregisterHotKey(_ token: CarbonHotKeyToken)
    func removeEventHandler()
}

/// Token sở hữu một `EventHotKeyRef` đã đăng ký.
final class CarbonHotKeyToken {
    fileprivate let ref: EventHotKeyRef?

    init(ref: EventHotKeyRef?) {
        self.ref = ref
    }
}

/// Cài đặt thật trên Carbon Event Manager.
@MainActor
final class SystemCarbonHotKeyPort: CarbonHotKeyPort {
    private var eventHandlerRef: EventHandlerRef?
    private let log = Logger(subsystem: "com.appz", category: "globalhotkey")

    func installEventHandler(refcon: UnsafeMutableRawPointer) -> Bool {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: OSType(kEventHotKeyPressed)
        )

        // Callback C không capture được: manager sở hữu được lấy lại từ `refcon` (userData) do
        // `InstallEventHandler` truyền vào, nên mỗi instance chỉ dispatch hotkey của chính nó.
        let callback: EventHandlerUPP = { _, inEvent, userData in
            guard let inEvent, let userData else { return OSStatus(eventNotHandledErr) }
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
            guard status == noErr else { return status }
            // Chỉ trả `noErr` khi đúng instance này xử lý: `noErr` khiến Carbon dừng chuỗi handler,
            // còn `eventNotHandledErr` chuyển tiếp sự kiện cho handler của manager sở hữu.
            let handled = AppzGlobalHotKeyManager.handlePress(
                refcon: userData,
                id: hotKeyID.id,
                signature: hotKeyID.signature
            )
            return handled ? noErr : OSStatus(eventNotHandledErr)
        }

        let status = InstallEventHandler(
            GetEventDispatcherTarget(),
            callback,
            1,
            &eventType,
            refcon,
            &eventHandlerRef
        )

        guard status == noErr else {
            eventHandlerRef = nil
            log.error("InstallEventHandler failed: OSStatus \(status, privacy: .public)")
            return false
        }
        return true
    }

    func registerHotKey(id: UInt32, signature: OSType, shortcut: AppzShortcut) -> CarbonHotKeyToken? {
        let eventHotKeyID = EventHotKeyID(signature: signature, id: id)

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
            log
                .error(
                    "RegisterEventHotKey failed id \(id, privacy: .public) keyCode \(shortcut.keyCode, privacy: .public) status \(status, privacy: .public)"
                )
            return nil
        }
        return CarbonHotKeyToken(ref: ref)
    }

    func unregisterHotKey(_ token: CarbonHotKeyToken) {
        guard let ref = token.ref else { return }
        UnregisterEventHotKey(ref)
    }

    func removeEventHandler() {
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }
}

/// Trình quản lý đăng ký phím tắt toàn cục hệ thống (Global HotKey) sử dụng Carbon Event Manager.
/// Đây là phương thức chuẩn, nhẹ nhất trên macOS, không polling và không gây tốn pin.
///
/// Mỗi instance tự cài handler Carbon riêng và nhận sự kiện qua `refcon` (không dùng singleton),
/// nên tạo instance thứ hai vẫn đăng ký và dispatch đúng action của chính nó.
///
/// ```swift
/// let id = AppzGlobalHotKeyManager.shared.register(shortcut: shortcut) { showPanel() }
/// // ...
/// AppzGlobalHotKeyManager.shared.unregisterAll()
/// ```
/// Toàn bộ API là `@MainActor`: handler Carbon hop về main actor trước khi chạy `action`.
@MainActor
public final class AppzGlobalHotKeyManager {
    /// Instance dùng chung cho các app chỉ cần một bộ phím tắt toàn cục.
    public static let shared = AppzGlobalHotKeyManager()

    /// Bộ đếm instance để mỗi manager có signature Carbon riêng: cặp (signature, id) là duy nhất trong
    /// process, nên instance thứ hai không bị `eventHotKeyExistsErr` khi cũng bắt đầu từ id 1.
    private static var instanceCounter: UInt32 = 0

    /// Signature Carbon của instance; đọc được từ callback C (nonisolated) để lọc sự kiện đồng bộ.
    nonisolated let signature: OSType
    private var registeredHotKeys: [UInt32: RegisteredHotKey] = [:]
    private var nextHotKeyID: UInt32 = 1
    private var eventHandlerInstalled = false
    private let port: any CarbonHotKeyPort

    private struct RegisteredHotKey {
        let id: UInt32
        let shortcut: AppzShortcut
        let token: CarbonHotKeyToken
        let action: () -> Void
    }

    /// Khởi tạo một manager riêng với backend Carbon của hệ thống.
    public convenience init() {
        self.init(port: SystemCarbonHotKeyPort())
    }

    /// Khởi tạo với backend tuỳ biến (dùng cho test).
    init(port: any CarbonHotKeyPort) {
        self.port = port
        Self.instanceCounter = Self.instanceCounter &+ 1
        // 'APZK' + số thứ tự instance.
        signature = OSType(0x4150_5A4B) &+ Self.instanceCounter
    }

    isolated deinit {
        // Unregister all hotkeys
        for item in registeredHotKeys.values {
            port.unregisterHotKey(item.token)
        }
        if eventHandlerInstalled {
            port.removeEventHandler()
        }
    }

    /// Đăng ký một phím tắt toàn cục với hành động thực thi
    /// - Returns: ID dùng cho ``unregister(id:)``, hoặc `nil` khi OS từ chối (thiếu quyền, phím đã bị chiếm...).
    @discardableResult
    public func register(shortcut: AppzShortcut, action: @escaping () -> Void) -> UInt32? {
        guard installCarbonHandlerIfNeeded() else { return nil }

        // Cùng một tổ hợp đã đăng ký: gỡ mục cũ trước (thay action) thay vì giữ entry cũ
        // và để Carbon từ chối đăng ký trùng trong im lặng.
        for existing in registeredHotKeys.values where existing.shortcut.keyCode == shortcut.keyCode
            && existing.shortcut.carbonModifiers == shortcut.carbonModifiers
        {
            unregister(id: existing.id)
        }

        let hotKeyID = nextHotKeyID
        nextHotKeyID += 1

        guard let token = port.registerHotKey(id: hotKeyID, signature: signature, shortcut: shortcut) else {
            return nil
        }

        registeredHotKeys[hotKeyID] = RegisteredHotKey(
            id: hotKeyID,
            shortcut: shortcut,
            token: token,
            action: action
        )

        return hotKeyID
    }

    /// Hủy đăng ký một phím tắt qua ID (không làm gì nếu ID không tồn tại).
    public func unregister(id: UInt32) {
        guard let item = registeredHotKeys.removeValue(forKey: id) else { return }
        port.unregisterHotKey(item.token)
    }

    /// Hủy tất cả các phím tắt đã đăng ký (giữ handler Carbon để lần `register` sau không phải cài lại).
    public func unregisterAll() {
        for item in registeredHotKeys.values {
            port.unregisterHotKey(item.token)
        }
        registeredHotKeys.removeAll()
    }

    /// Nhận sự kiện `kEventHotKeyPressed` từ callback Carbon và chuyển về main actor.
    /// `refcon` là con trỏ tới manager đã cài handler — nhờ vậy không dispatch nhầm sang `shared`.
    /// `signature` phải khớp instance sở hữu `refcon`: nếu không, trả `false` và không dispatch gì
    /// (hai manager trong cùng process đều đánh ID từ 1, nên chỉ signature phân biệt được chúng).
    /// - Returns: `true` khi sự kiện thuộc instance này và đã được đưa về main actor.
    @discardableResult
    nonisolated static func handlePress(
        refcon: UnsafeMutableRawPointer,
        id: UInt32,
        signature: OSType
    ) -> Bool {
        let manager = Unmanaged<AppzGlobalHotKeyManager>.fromOpaque(refcon).takeUnretainedValue()
        guard manager.signature == signature else { return false }
        Task { @MainActor in
            manager.dispatchHotKey(id: id)
        }
        return true
    }

    @discardableResult
    private func installCarbonHandlerIfNeeded() -> Bool {
        guard !eventHandlerInstalled else { return true }

        let installed = port.installEventHandler(refcon: UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()))
        // Chỉ đánh dấu đã cài khi OS thực sự nhận: nếu không, lần register sau sẽ thử lại.
        eventHandlerInstalled = installed
        return installed
    }

    private func dispatchHotKey(id: UInt32) {
        if let item = registeredHotKeys[id] {
            item.action()
        }
    }
}
