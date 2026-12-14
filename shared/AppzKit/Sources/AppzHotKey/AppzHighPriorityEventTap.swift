import AppKit
import ApplicationServices
import Foundation
import os

/// Bộ chặn sự kiện phím mức ưu tiên cao nhất trên macOS (.cghidEventTap / .headInsertEventTap).
/// Đảm bảo khi đang trong chế độ gán phím:
/// 1. Có quyền ưu tiên cao nhất trong toàn bộ hệ thống (đứng trước WindowServer, Spotlight, Mission Control, App Menus).
/// 2. Chặn hoàn toàn (swallow/consume bằng cách trả về nil) mọi kích hoạt phím khác để không làm gián đoạn việc gán phím.
///
/// ## An toàn luồng
/// `start()`/`stop()`/`mode` được gọi được từ bất kỳ luồng nào (ví dụ `seek` giữ tap trong seam
/// `EventTapLifecycle` không `@MainActor`). Toàn bộ trạng thái thay đổi nằm trong `OSAllocatedUnfairLock`
/// và chỉ được đọc/ghi qua accessor có khoá, nên kiểu là `Sendable` thật — không còn `@unchecked Sendable`.
/// Handler `onEvent` được gọi **ngoài** vùng khoá (giống bản trước), nên handler có thể gọi lại `stop()`
/// ngay trong callback mà không deadlock.
///
/// ## Chế độ
/// `hidTap` (tốt nhất) → `sessionTap` → `localMonitorOnly` là thứ tự fallback khi OS từ chối cấp tap.
public final class AppzHighPriorityEventTap: Sendable {
    /// Callback nhận sự kiện đã chuẩn hoá. Trả `true` để NUỐT sự kiện (return nil ở tầng C API).
    public typealias EventHandler = @Sendable (NSEvent.EventType, UInt16, NSEvent.ModifierFlags, String?) -> Bool

    /// Like `EventHandler`, but `charactersIgnoringModifiers` is only resolved when the
    /// provider closure is invoked — consumers that ignore characters pay nothing for it.
    public typealias EventHandlerWithCharactersProvider =
        @Sendable (NSEvent.EventType, UInt16, NSEvent.ModifierFlags, @escaping () -> String?) -> Bool

    private enum Handler {
        case fixed(EventHandler)
        case charactersProvider(EventHandlerWithCharactersProvider)
    }

    /// Chế độ chặn sự kiện hiện tại của tap.
    public enum Mode: Sendable, Equatable {
        /// Chưa cài gì (chưa `start()` hoặc đã `stop()`).
        case stopped
        /// `.cghidEventTap` + `.headInsertEventTap` — quyền ưu tiên cao nhất.
        case hidTap
        /// `.cgSessionEventTap` + `.headInsertEventTap` — dự phòng ở mức session.
        case sessionTap
        /// Chỉ `NSEvent` local monitor: chỉ bắt được sự kiện trong app hiện tại.
        case localMonitorOnly
    }

    /// Trạng thái thay đổi, chỉ truy cập dưới `state` lock.
    private struct State {
        var handle: (any AppzEventTapHandle)?
        var localMonitor: Any?
        var mode: Mode = .stopped
    }

    private let handler: Handler
    private let installer: any AppzEventTapInstaller
    private let state: OSAllocatedUnfairLock<State>

    /// Khởi tạo với handler. Nếu handler trả về `true` nghĩa là sự kiện đã được tiêu thụ và cần CHẶN HOÀN TOÀN (return nil).
    public convenience init(onEvent: @escaping EventHandler) {
        self.init(onEvent: onEvent, installer: SystemEventTapInstaller())
    }

    /// Khởi tạo với handler nhận characters qua provider closure: chỉ đọc
    /// `charactersIgnoringModifiers` khi closure được gọi.
    public convenience init(onEventWithCharactersProvider: @escaping EventHandlerWithCharactersProvider) {
        self.init(handler: .charactersProvider(onEventWithCharactersProvider), installer: SystemEventTapInstaller())
    }

    /// Khởi tạo với seam cài tap tuỳ biến (test double: không mở CGEvent tap thật).
    convenience init(onEvent: @escaping EventHandler, installer: any AppzEventTapInstaller) {
        self.init(handler: .fixed(onEvent), installer: installer)
    }

    private init(handler: Handler, installer: any AppzEventTapInstaller) {
        self.handler = handler
        self.installer = installer
        state = OSAllocatedUnfairLock(uncheckedState: State())
    }

    /// Delivers an event to the handler, resolving key characters lazily for provider handlers.
    private func deliver(type: NSEvent.EventType, keyCode: UInt16, flags: NSEvent.ModifierFlags, event: NSEvent) -> Bool {
        switch handler {
        case let .fixed(onEvent):
            return onEvent(type, keyCode, flags, Self.keyCharacters(of: event))
        case let .charactersProvider(onEvent):
            return onEvent(type, keyCode, flags) { Self.keyCharacters(of: event) }
        }
    }

    deinit {
        stop()
    }

    /// Chế độ hiện tại. Luôn đọc dưới khoá nên nhất quán kể cả khi `start()`/`stop()` chạy song song.
    public var mode: Mode {
        state.withLock { $0.mode }
    }

    /// `charactersIgnoringModifiers` ném NSInternalInconsistencyException với sự kiện không phải phím
    /// (flagsChanged khi bấm ⌘/⇧/⌥/⌃). Ngoại lệ văng giữa callback event tap làm hỏng vòng lặp sự kiện
    /// của app, nên chỉ đọc ký tự với keyDown/keyUp.
    static func keyCharacters(of event: NSEvent) -> String? {
        switch event.type {
        case .keyDown, .keyUp:
            event.charactersIgnoringModifiers
        default:
            nil
        }
    }

    /// Bắt đầu lắng nghe và chặn sự kiện ở mức cao nhất.
    ///
    /// Idempotent: nếu đã có tap/monitor đang chạy thì gọi lại không tạo thêm tài nguyên.
    /// Fallback theo thứ tự `.hidTap` → `.sessionTap` → `.localMonitorOnly`.
    public func start() {
        // Toàn bộ quá trình dựng tap chạy dưới khoá: hai lần `start()` đồng thời không thể tạo hai tap.
        let needsLocalMonitor = state.withLockUnchecked { state -> Bool in
            guard state.mode == .stopped, state.handle == nil, state.localMonitor == nil else { return false }

            let eventMask = CGEventMask(1 << CGEventType.keyDown.rawValue)
                | CGEventMask(1 << CGEventType.keyUp.rawValue)
                | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
            // Callback C không capture được: `userInfo` mang con trỏ chưa retain tới self.
            let userInfo = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())

            let callback: CGEventTapCallBack = { _, type, event, info in
                guard let info else {
                    return Unmanaged.passUnretained(event)
                }
                let tap = Unmanaged<AppzHighPriorityEventTap>.fromOpaque(info).takeUnretainedValue()
                // QUYỀN ƯU TIÊN CAO NHẤT: trả nil để nuốt/chặn hoàn toàn sự kiện khỏi hệ thống và các app khác.
                return tap.handleCGEvent(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
            }

            // 1. HID Event Tap ưu tiên cao nhất (.headInsertEventTap tại .cghidEventTap)
            if let handle = installer.installSystemTap(
                location: .hid,
                eventMask: eventMask,
                callback: callback,
                userInfo: userInfo
            ) {
                state.handle = handle
                state.mode = .hidTap
                handle.setEnabled(true)
                return false
            }

            // 2. Dự phòng 1: Session Event Tap (.headInsertEventTap tại .cgSessionEventTap)
            if let handle = installer.installSystemTap(
                location: .session,
                eventMask: eventMask,
                callback: callback,
                userInfo: userInfo
            ) {
                state.handle = handle
                state.mode = .sessionTap
                handle.setEnabled(true)
                return false
            }

            // 3. Dự phòng 2: Local Event Monitor. Cài ngay trên main thread (không async) để không lạc
            // handle nếu `stop()` chạy trước khối async.
            state.mode = .localMonitorOnly
            return true
        }
        if needsLocalMonitor {
            installLocalMonitorIfActive()
        }
    }

    /// Dừng chặn và hủy event tap. Idempotent: gọi nhiều lần liên tiếp (kể cả sau `deinit`) không có tác dụng phụ.
    public func stop() {
        state.withLockUnchecked { state in
            if let handle = state.handle {
                handle.setEnabled(false)
                handle.invalidate()
                state.handle = nil
            }
            if let monitor = state.localMonitor {
                installer.removeLocalMonitor(monitor)
                state.localMonitor = nil
            }
            state.mode = .stopped
        }
    }

    // MARK: - Event delivery

    /// Nhận `CGEvent` thô từ callback C của event tap. Trả `true` để nuốt sự kiện.
    /// Không giữ khoá khi gọi `onEvent` để handler có thể `stop()` ngay trong callback.
    func handleCGEvent(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            reEnableActiveTap()
            return false
        }
        guard let nsEvent = NSEvent(cgEvent: event) else { return false }
        return deliver(type: nsEvent.type, keyCode: nsEvent.keyCode, flags: nsEvent.modifierFlags, event: nsEvent)
    }

    // MARK: - Private

    /// Bật lại tap sau khi OS tự tắt (`tapDisabledByTimeout` / `tapDisabledByUserInput`).
    private func reEnableActiveTap() {
        state.withLockUnchecked { $0.handle?.setEnabled(true) }
    }

    /// Cài local monitor (chế độ dự phòng) chỉ khi vẫn còn ở chế độ đó và chưa có monitor.
    /// Chạy đồng bộ trên main thread; closure giữ `self` yếu nên không tạo retain cycle self <-> monitor.
    private func installLocalMonitorIfActive() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.installLocalMonitorIfActive()
            }
            return
        }

        let stillWanted = state.withLockUnchecked { state in
            state.mode == .localMonitorOnly && state.localMonitor == nil && state.handle == nil
        }
        guard stillWanted else { return }

        let monitor = installer.addLocalMonitor { [weak self] event in
            guard let self else { return false }
            return deliver(type: event.type, keyCode: event.keyCode, flags: event.modifierFlags, event: event)
        }
        // `stop()` có thể đã chạy trong lúc addLocalMonitor chạy: chỉ lưu khi vẫn còn hiệu lực, nếu không gỡ ngay.
        let stored = state.withLockUnchecked { state -> Bool in
            guard state.mode == .localMonitorOnly, state.localMonitor == nil, let monitor else { return false }
            state.localMonitor = monitor
            return true
        }
        if !stored, let monitor {
            installer.removeLocalMonitor(monitor)
        }
    }
}
