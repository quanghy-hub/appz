import AppKit
import Combine
import Foundation

/// Bộ điều khiển quá trình ghi nhận và gán phím tắt (Shortcut Recording Engine).
/// Tích hợp `AppzHighPriorityEventTap` nhằm đảm bảo quyền ưu tiên tối thượng và ngăn mọi kích hoạt khác khi đang gán.
@MainActor
public final class AppzShortcutRecorder: ObservableObject {
    @Published public private(set) var isRecording: Bool = false
    @Published public private(set) var activeModifiers: [AppzKeyModifier] = []
    @Published public private(set) var currentShortcut: AppzShortcut?

    private var eventTap: AppzHighPriorityEventTap?
    private var pendingModifierShortcut: AppzShortcut?
    public var onShortcutRecorded: ((AppzShortcut?) -> Void)?

    public init(initialShortcut: AppzShortcut? = nil) {
        self.currentShortcut = initialShortcut
    }

    /// Bắt đầu ghi nhận phím tắt với quyền chặn cao nhất
    public func startRecording(completion: ((AppzShortcut?) -> Void)? = nil) {
        guard !isRecording else { return }
        isRecording = true
        activeModifiers = []
        pendingModifierShortcut = nil
        if let completion {
            self.onShortcutRecorded = completion
        }

        let tap = AppzHighPriorityEventTap { [weak self] type, keyCode, flags, characters in
            guard let self else { return false }
            return MainActor.assumeIsolated {
                self.handleRawEvent(type: type, keyCode: keyCode, modifierFlags: flags, characters: characters)
            }
        }
        self.eventTap = tap
        tap.start()
    }

    /// Hủy ghi nhận phím tắt
    public func stopRecording(notify: Bool = true) {
        guard isRecording else { return }
        isRecording = false
        activeModifiers = []
        pendingModifierShortcut = nil
        eventTap?.stop()
        eventTap = nil

        if notify {
            onShortcutRecorded?(currentShortcut)
        }
    }

    /// Xử lý sự kiện từ Event Tap ưu tiên cao
    private func handleRawEvent(
        type: NSEvent.EventType,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        characters: String?
    ) -> Bool {
        // Phím Esc (keyCode 53): Hủy ghi và đóng
        if keyCode == 53 && type == .keyDown {
            stopRecording(notify: false)
            onShortcutRecorded?(nil)
            return true
        }

        // Phím Delete (keyCode 51): Xóa shortcut hiện tại
        if keyCode == 51 && type == .keyDown && modifierFlags.appzKeyModifiers.isEmpty {
            currentShortcut = nil
            stopRecording(notify: true)
            return true
        }

        if type == .flagsChanged {
            activeModifiers = modifierFlags.appzKeyModifiers
            // Lưu modifier đơn lẻ làm ứng viên nếu nhả phím
            if let mod = singleModifier(from: keyCode, flags: modifierFlags) {
                pendingModifierShortcut = AppzShortcut(modifiers: [mod], keyCode: keyCode, keyLabel: "")
            } else if modifierFlags.appzKeyModifiers.isEmpty, let single = pendingModifierShortcut {
                // Nhả modifier đơn lẻ -> chấp nhận gán nếu cần
                currentShortcut = single
                stopRecording(notify: true)
            }
            return true // Nuốt sự kiện flagsChanged
        }

        if type == .keyDown {
            pendingModifierShortcut = nil
            let label = AppzKeyNameResolver.label(for: keyCode, charactersIgnoringModifiers: characters)
            let shortcut = AppzShortcut(modifiers: modifierFlags.appzKeyModifiers, keyCode: keyCode, keyLabel: label)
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
        switch keyCode {
        case 55, 54: return .command
        case 59, 62: return .control
        case 58, 61: return .option
        case 56, 60: return .shift
        case 63: return .function
        default: return nil
        }
    }
}
