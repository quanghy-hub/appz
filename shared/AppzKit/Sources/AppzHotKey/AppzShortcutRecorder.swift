import AppKit
import Combine
import Foundation

/// Bộ điều khiển quá trình ghi nhận và gán phím tắt (Shortcut Recording Engine).
/// Tích hợp `AppzHighPriorityEventTap` nhằm đảm bảo quyền ưu tiên tối thượng và ngăn mọi kích hoạt khác khi đang gán.
///
/// Toàn bộ API là `@MainActor` (SwiftUI/AppKit gọi từ UI). Phía dưới, event tap nhận sự kiện trên main run loop
/// nên `handleRawEvent` chạy an toàn trên main actor; logic lọc tách riêng để test được không cần tap thật.
///
/// Luồng điển hình:
/// ```swift
/// let recorder = AppzShortcutRecorder(initialShortcut: stored)
/// recorder.startRecording { shortcut in
///     stored = shortcut // nil nghĩa là người dùng xoá phím tắt
/// }
/// ```
@MainActor
public final class AppzShortcutRecorder: ObservableObject {
    /// `true` khi đang chờ người dùng bấm tổ hợp phím.
    @Published public private(set) var isRecording: Bool = false
    /// Các modifier đang được giữ, dùng để vẽ phản hồi trực tiếp trên UI.
    @Published public private(set) var activeModifiers: [AppzKeyModifier] = []
    /// Phím tắt mới nhất (nil khi chưa gán hoặc người dùng vừa xoá bằng Delete).
    @Published public private(set) var currentShortcut: AppzShortcut?

    private var eventTap: AppzHighPriorityEventTap?
    private var pendingModifierOnly: AppzKeyModifier?
    /// Phím tắt tại thời điểm bắt đầu phiên ghi; Esc khôi phục và thông báo lại giá trị này
    /// (thay vì xoá như trước đây). `nil` chỉ khi chưa có phím tắt nào được gán từ đầu.
    private var shortcutBeforeRecording: AppzShortcut?
    private let installer: any AppzEventTapInstaller
    /// Callback phát ra khi phiên ghi kết thúc: `nil` = người dùng xoá phím tắt, `.some` = phím tắt mới.
    public var onShortcutRecorded: ((AppzShortcut?) -> Void)?

    /// Khởi tạo recorder, có thể mang sẵn phím tắt đã lưu của app.
    public init(initialShortcut: AppzShortcut? = nil) {
        currentShortcut = initialShortcut
        shortcutBeforeRecording = initialShortcut
        installer = SystemEventTapInstaller()
    }

    /// Khởi tạo với seam cài event tap tuỳ biến (test soak: không mở CGEvent tap thật).
    init(initialShortcut: AppzShortcut? = nil, installer: any AppzEventTapInstaller) {
        currentShortcut = initialShortcut
        shortcutBeforeRecording = initialShortcut
        self.installer = installer
    }

    /// Đồng bộ phím tắt đã lưu vào recorder trước khi ghi (dùng bởi `AppzShortcutRecorderField`,
    /// nơi binding là nguồn sự thật nhưng recorder không biết giá trị đó ở lần ghi đầu tiên).
    /// Internal để không mở rộng public API; no-op khi đang ghi.
    func synchronizeCurrentShortcut(_ shortcut: AppzShortcut?) {
        guard !isRecording else { return }
        currentShortcut = shortcut
        shortcutBeforeRecording = shortcut
    }

    /// Bắt đầu ghi nhận phím tắt với quyền chặn cao nhất.
    /// Idempotent: đang ghi rồi thì gọi lại không tạo thêm event tap.
    /// - Parameter completion: callback nhận phím tắt mới (`nil` khi người dùng xoá).
    public func startRecording(completion: ((AppzShortcut?) -> Void)? = nil) {
        guard !isRecording else { return }
        shortcutBeforeRecording = currentShortcut
        isRecording = true
        activeModifiers = []
        pendingModifierOnly = nil
        if let completion {
            onShortcutRecorded = completion
        }

        let tap = AppzHighPriorityEventTap(onEvent: { [weak self] type, keyCode, flags, characters in
            guard let self else { return false }
            // Callback chạy trên main run loop (xem `SystemEventTapInstaller`), nên assumeIsolated là hợp lệ.
            return MainActor.assumeIsolated {
                self.handleRawEvent(type: type, keyCode: keyCode, modifierFlags: flags, characters: characters)
            }
        }, installer: installer)
        eventTap = tap
        tap.start()
    }

    /// Hủy ghi nhận phím tắt. Idempotent: gọi nhiều lần (đóng cửa sổ + `deinit`) không gây tác dụng phụ.
    /// - Parameter notify: `true` để phát `onShortcutRecorded` với phím tắt hiện tại.
    public func stopRecording(notify: Bool = true) {
        guard isRecording else { return }
        isRecording = false
        activeModifiers = []
        pendingModifierOnly = nil
        eventTap?.stop()
        eventTap = nil

        if notify {
            onShortcutRecorded?(currentShortcut)
        }
    }

    /// Xử lý sự kiện từ Event Tap ưu tiên cao. Internal để test được logic lọc mà không mở event tap thật.
    /// - Returns: `true` khi sự kiện bị nuốt (không cho hệ thống/app khác nhận).
    func handleRawEvent(
        type: NSEvent.EventType,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        characters: String?
    ) -> Bool {
        // Phím Esc (keyCode 53): Huỷ ghi, khôi phục phím tắt trước khi ghi và thông báo lại snapshot đó.
        // Chỉ Delete (bên dưới) mới xoá phím tắt bằng cách thông báo `nil`.
        if keyCode == 53, type == .keyDown {
            currentShortcut = shortcutBeforeRecording
            stopRecording(notify: false)
            onShortcutRecorded?(shortcutBeforeRecording)
            return true
        }

        // Phím Delete (keyCode 51): Xóa shortcut hiện tại
        if keyCode == 51, type == .keyDown, modifierFlags.appzKeyModifiers.isEmpty {
            currentShortcut = nil
            stopRecording(notify: true)
            return true
        }

        if type == .flagsChanged {
            activeModifiers = modifierFlags.appzKeyModifiers
            if let modifier = singleModifier(from: keyCode, flags: modifierFlags) {
                // Modifier đơn lẻ không phải global hotkey hợp lệ (không đăng ký được, parse lại ra nil)
                pendingModifierOnly = modifier
            } else if modifierFlags.appzKeyModifiers.isEmpty, pendingModifierOnly != nil {
                // Nhả modifier mà không bấm phím nào -> từ chối, báo tiếng bíp và tiếp tục chờ tổ hợp khác
                pendingModifierOnly = nil
                NSSound.beep()
            }
            return true // Nuốt sự kiện flagsChanged
        }

        if type == .keyDown {
            pendingModifierOnly = nil
            let label = AppzKeyNameResolver.label(for: keyCode, charactersIgnoringModifiers: characters)
            let shortcut = AppzShortcut(modifiers: modifierFlags.appzKeyModifiers, keyCode: keyCode, keyLabel: label)
            // Tổ hợp không đăng ký được làm global hotkey (không modifier, hoặc chỉ fn): báo bíp và
            // tiếp tục ghi như đường modifier-only, thay vì lưu phím gõ thường.
            guard shortcut.isValidGlobalHotKey else {
                NSSound.beep()
                return true
            }
            currentShortcut = shortcut
            stopRecording(notify: true)
            return true // Nuốt sự kiện keyDown
        }

        if type == .keyUp {
            return true // Nuốt sự kiện keyUp chống rò rỉ kích hoạt khi nhả phím
        }

        return false
    }

    private func singleModifier(from keyCode: UInt16, flags: NSEvent.ModifierFlags) -> AppzKeyModifier? {
        guard !flags.appzKeyModifiers.isEmpty else { return nil }
        return AppzKeyModifier.modifier(forKeyCode: keyCode)
    }
}
