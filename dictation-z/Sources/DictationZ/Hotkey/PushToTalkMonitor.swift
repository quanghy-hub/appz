import AppKit
import ApplicationServices
import AppzHotKey
import Foundation

/// Tổ hợp phím tắt để nói: nhấn-thả (toggle) hoặc giữ (hold); Esc huỷ. Không nuốt sự kiện.
@MainActor
final class PushToTalkMonitor {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    /// Tổ hợp nhấn-thả nhanh, không kèm phím khác.
    var onTap: (() -> Void)?
    /// Phím khác được bấm khi tổ hợp đang giữ (⌥⌘+Delete…): huỷ bản thu vừa bắt đầu.
    var onChord: (() -> Void)?
    var onCancel: (() -> Void)?
    /// Đang thu hoặc đang xử lý; Esc chỉ huỷ khi `true`. AppDelegate nối vào controller.
    var isBusy: (() -> Bool)?

    /// Giới hạn để một lần nhấn vẫn được coi là "bấm" chứ không phải giữ.
    private static let tapMaxDuration: TimeInterval = 0.6
    private nonisolated static let escapeKeyCode: UInt16 = 53

    /// `nil` = phím tắt đang tắt: chỉ còn Esc được theo dõi.
    private var shortcut: AppzShortcut?
    private var tap: AppzHighPriorityEventTap?
    private var isDown = false
    private var downAt: Date?
    private var chorded = false
    /// Esc đang được giữ: bỏ qua key repeat, chỉ huỷ một lần cho mỗi lần nhấn.
    private var escapeDown = false

    /// Chế độ của event tap hiện tại (`.stopped` khi chưa cài hoặc đã dừng).
    var tapMode: AppzHighPriorityEventTap.Mode {
        tap?.mode ?? .stopped
    }

    /// Chỉ `true` khi tap thật sự ở mức hệ thống (`.hidTap`/`.sessionTap`).
    /// `.localMonitorOnly` chỉ bắt sự kiện trong app nên không tính là đang theo dõi.
    var isMonitoring: Bool {
        Self.isSystemTap(tapMode)
    }

    private nonisolated static func isSystemTap(_ mode: AppzHighPriorityEventTap.Mode) -> Bool {
        mode == .hidTap || mode == .sessionTap
    }

    static func accessibilityGranted() -> Bool {
        AXIsProcessTrusted()
    }

    static func promptAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func start() {
        if let tap {
            guard !Self.isSystemTap(tap.mode) else { return }
            // Tap dự phòng (`.localMonitorOnly`) sau khi được cấp Accessibility: thay bằng tap hệ thống.
            DebugLog.write("hotkey replacing tap mode=\(tap.mode) (not a system tap)")
            tap.stop()
            self.tap = nil
            resetState()
        }
        install()
    }

    /// Đổi tổ hợp phím giữa chừng. Callback đọc `shortcut` hiện tại nên không cần dựng lại event tap.
    func update(shortcut newShortcut: AppzShortcut?) {
        guard newShortcut != shortcut else { return }
        shortcut = newShortcut
        resetState()
    }

    func stop() {
        tap?.stop()
        tap = nil
        resetState()
    }

    private func install() {
        // Giữ sự kiện đi tiếp (return false): app khác vẫn nhận phím như bình thường.
        // Callback chạy trên main run loop: gọi thẳng handler để giữ đúng thứ tự keyDown/keyUp.
        let tap = AppzHighPriorityEventTap { [weak self] type, code, flags, _ in
            MainActor.assumeIsolated { self?.handle(type: type, keyCode: code, flags: flags) }
            return false
        }
        tap.start()
        self.tap = tap
    }

    /// Tập modifier của sự kiện (bit `.maskControl`/`.maskAlternate`/`.maskShift`/`.maskCommand`/`.maskSecondaryFn`).
    private nonisolated static func modifiers(from flags: NSEvent.ModifierFlags) -> Set<AppzKeyModifier> {
        let relevant: NSEvent.ModifierFlags = [.control, .option, .shift, .command, .function]
        return Set(flags.intersection(relevant).appzKeyModifiers)
    }

    private func resetState() {
        isDown = false
        downAt = nil
        chorded = false
        escapeDown = false
    }

    private var shortcutLabel: String {
        shortcut?.displayString ?? "-"
    }

    private func handle(type: NSEvent.EventType, keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        if type == .keyDown, keyCode == Self.escapeKeyCode {
            handleEscape()
            return
        }
        if type == .keyUp, keyCode == Self.escapeKeyCode {
            escapeDown = false
            return
        }
        guard let shortcut else { return }

        switch type {
        case .keyDown where keyCode == shortcut.keyCode && Self.modifiers(from: flags) == Set(shortcut.modifiers):
            handleShortcutDown()
        case .keyDown:
            // Phím khác bấm khi tổ hợp đang giữ (⌥⌘+Delete, ⌘+mũi tên…) không phải là giữ để nói.
            handleOtherKeyDown()
        case .keyUp where keyCode == shortcut.keyCode:
            // Chỉ so keyCode: người dùng có thể nhả phím bổ trợ trước phím chính.
            handleShortcutUp()
        default:
            break
        }
    }

    private func handleShortcutDown() {
        // Key repeat (giữ phím) không mở thêm phiên thu.
        guard !isDown else { return }
        isDown = true
        downAt = Date()
        chorded = false
        // Lần nhấn mới: bỏ trạng thái Esc còn sót nếu lần keyUp trước bị lỡ.
        escapeDown = false
        DebugLog.write("hotkey \(shortcutLabel) down=true")
        onPress?()
    }

    private func handleShortcutUp() {
        guard isDown else { return }
        isDown = false
        DebugLog.write("hotkey \(shortcutLabel) down=false")
        if chorded {
            // Tổ hợp đã huỷ bản thu: nhả phím không được kết thúc/chèn.
            DebugLog.write("hotkey \(shortcutLabel) up after chord: ignored")
            downAt = nil
            chorded = false
            return
        }

        let duration = Date().timeIntervalSince(downAt ?? Date())
        let wasTap = duration < Self.tapMaxDuration
        DebugLog.write("hotkey up duration=\(String(format: "%.2f", duration)) tap=\(wasTap)")
        downAt = nil
        onRelease?()
        if wasTap {
            onTap?()
        }
    }

    /// Phím khác bấm khi tổ hợp đang giữ. Lần nhả sau đó bị bỏ qua (xem `handleShortcutUp`).
    private func handleOtherKeyDown() {
        guard isDown, !chorded else { return }
        chorded = true
        DebugLog.write("hotkey \(shortcutLabel) chord: cancel")
        onChord?()
    }

    /// Esc huỷ, nhưng chỉ khi đang thu/xử lý và không phải key repeat. Sự kiện vẫn đi tiếp.
    private func handleEscape() {
        guard !escapeDown else { return }
        escapeDown = true
        guard isBusy?() ?? false else { return }
        DebugLog.write("escape cancel")
        onCancel?()
    }
}
