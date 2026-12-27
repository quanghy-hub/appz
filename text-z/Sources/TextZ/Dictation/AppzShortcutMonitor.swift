import AppKit
import ApplicationServices
import AppzHotKey
import Foundation

/// Theo dõi một tổ hợp phím toàn cục: nhấn-thả (toggle) hoặc giữ (hold); Esc huỷ.
/// Nuốt đúng tổ hợp phím tắt đã khớp (để app đích như Muse/Gemini/Telegram không nhận ký tự điều khiển như `\x1a` từ ⌃⌥Z); các phím khác và Esc vẫn đi tiếp.
///
/// Dùng chung cho các app có hotkey kiểu "bấm để nói" (push-to-talk).
/// Event tap bên dưới là `AppzHighPriorityEventTap` (hid → session → local monitor).
@MainActor
public final class AppzShortcutMonitor {
    public var onPress: (() -> Void)?
    public var onRelease: (() -> Void)?
    /// Tổ hợp nhấn-thả nhanh, không kèm phím khác.
    public var onTap: (() -> Void)?
    /// Phím khác được bấm khi tổ hợp đang giữ (⌥⌘+Delete…): huỷ bản thu vừa bắt đầu.
    public var onChord: (() -> Void)?
    public var onCancel: (() -> Void)?
    /// Đang thu hoặc đang xử lý; Esc chỉ huỷ khi `true`.
    public var isBusy: (() -> Bool)?

    /// Giới hạn để một lần nhấn vẫn được coi là "bấm" chứ không phải giữ.
    private static let tapMaxDuration: TimeInterval = 0.6

    private let escapeKeyCode: UInt16
    private let log: (String) -> Void
    /// `nil` = phím tắt đang tắt: chỉ còn Esc được theo dõi.
    private var shortcut: AppzShortcut?
    private var tap: AppzHighPriorityEventTap?
    private var isDown = false
    private var downAt: Date?
    private var chorded = false
    /// Esc đang được giữ: bỏ qua key repeat, chỉ huỷ một lần cho mỗi lần nhấn.
    private var escapeDown = false

    public init(escapeKeyCode: UInt16 = 53, log: @escaping (String) -> Void = { _ in }) {
        self.escapeKeyCode = escapeKeyCode
        self.log = log
    }

    /// Chế độ của event tap hiện tại (`.stopped` khi chưa cài hoặc đã dừng).
    public var tapMode: AppzHighPriorityEventTap.Mode {
        tap?.mode ?? .stopped
    }

    /// Chỉ `true` khi tap thật sự ở mức hệ thống (`.hidTap`/`.sessionTap`).
    /// `.localMonitorOnly` chỉ bắt sự kiện trong app nên không tính là đang theo dõi.
    public var isMonitoring: Bool {
        Self.isSystemTap(tapMode)
    }

    private nonisolated static func isSystemTap(_ mode: AppzHighPriorityEventTap.Mode) -> Bool {
        mode == .hidTap || mode == .sessionTap
    }

    public static func accessibilityGranted() -> Bool {
        AXIsProcessTrusted()
    }

    public func start() {
        if let tap {
            guard !Self.isSystemTap(tap.mode) else { return }
            // Tap dự phòng (`.localMonitorOnly`) sau khi được cấp Accessibility: thay bằng tap hệ thống.
            log("hotkey replacing tap mode=\(tap.mode) (not a system tap)")
            tap.stop()
            self.tap = nil
            resetState()
        }
        install()
    }

    /// Đổi tổ hợp phím giữa chừng. Callback đọc `shortcut` hiện tại nên không cần dựng lại event tap.
    public func update(shortcut newShortcut: AppzShortcut?) {
        guard newShortcut != shortcut else { return }
        shortcut = newShortcut
        resetState()
    }

    public func stop() {
        tap?.stop()
        tap = nil
        resetState()
    }

    private func install() {
        // Nuốt đúng tổ hợp phím tắt đã khớp (return true); các phím khác và Esc vẫn đi tiếp.
        // Callback chạy trên main run loop: gọi thẳng handler để giữ đúng thứ tự keyDown/keyUp.
        let tap = AppzHighPriorityEventTap(onEventWithCharactersProvider: { [weak self] type, code, flags, _ in
            MainActor.assumeIsolated { self?.handle(type: type, keyCode: code, flags: flags) ?? false }
        })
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

    /// Trả `true` để nuốt sự kiện (chỉ với đúng tổ hợp phím tắt đã khớp và keyUp tương ứng).
    @discardableResult
    func handle(type: NSEvent.EventType, keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        if type == .keyDown, keyCode == escapeKeyCode {
            handleEscape()
            return false
        }
        if type == .keyUp, keyCode == escapeKeyCode {
            escapeDown = false
            return false
        }
        guard let shortcut else { return false }

        switch type {
        case .keyDown where keyCode == shortcut.keyCode && Self.modifiers(from: flags) == Set(shortcut.modifiers):
            handleShortcutDown()
            return true
        case .keyDown:
            // Phím khác bấm khi tổ hợp đang giữ (⌥⌘+Delete, ⌘+mũi tên…) không phải là giữ để nói.
            handleOtherKeyDown()
            return false
        case .keyUp where keyCode == shortcut.keyCode:
            // Chỉ so keyCode: người dùng có thể nhả phím bổ trợ trước phím chính.
            return handleShortcutUp()
        default:
            return false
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
        log("hotkey \(shortcutLabel) down=true")
        onPress?()
    }

    private func handleShortcutUp() -> Bool {
        guard isDown else { return false }
        isDown = false
        log("hotkey \(shortcutLabel) down=false")
        if chorded {
            // Tổ hợp đã huỷ bản thu: nhả phím không được kết thúc/chèn.
            log("hotkey \(shortcutLabel) up after chord: ignored")
            downAt = nil
            chorded = false
            return true
        }

        let duration = Date().timeIntervalSince(downAt ?? Date())
        let wasTap = duration < Self.tapMaxDuration
        log("hotkey up duration=\(String(format: "%.2f", duration)) tap=\(wasTap)")
        downAt = nil
        onRelease?()
        if wasTap {
            onTap?()
        }
        return true
    }

    /// Phím khác bấm khi tổ hợp đang giữ. Lần nhả sau đó bị bỏ qua (xem `handleShortcutUp`).
    private func handleOtherKeyDown() {
        guard isDown, !chorded else { return }
        chorded = true
        log("hotkey \(shortcutLabel) chord: cancel")
        onChord?()
    }

    /// Esc huỷ, nhưng chỉ khi đang thu/xử lý và không phải key repeat. Sự kiện vẫn đi tiếp.
    private func handleEscape() {
        guard !escapeDown else { return }
        escapeDown = true
        // Đánh dấu chorded nếu tổ hợp phím tắt vẫn đang giữ để nhả Z không tự bật lại phiên mới.
        if isDown {
            chorded = true
        }
        guard isBusy?() ?? false else { return }
        log("escape cancel")
        onCancel?()
    }
}
