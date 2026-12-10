import AppKit
import AppzPasteboard
import Carbon.HIToolbox
import Foundation

/// Chèn text vào app đang focus: clipboard + ⌘V rồi khôi phục clipboard.
/// Chờ modifier nhả hết trước khi ⌘V để Fn/⌥ còn giữ không biến thành phím tắt khác.
enum TextInserter {
    enum Outcome: Equatable {
        case pasted
        case copiedOnly
        /// Chỉ copy được vì thiếu quyền Accessibility (khác với các lý do an toàn khác).
        case copiedOnlyNeedsAccessibility
        /// Không đụng vào clipboard vì không thể khôi phục trung thực (promised/lazy item).
        case blocked(String)
    }

    /// Dấu riêng ghi kèm transcript để biết clipboard vẫn là bản của mình:
    /// clipboard manager hay user copy thứ khác đều làm mất dấu này.
    private static let transcriptMarker = AppzPasteboardMarker(
        type: NSPasteboard.PasteboardType("com.best.dictationz.transcript"),
        value: "1"
    )
    private static let restoreDelay = Duration.milliseconds(600)
    /// Khi user phải tự dán, transcript chỉ được nằm trên clipboard tối đa 60 s.
    private static let cleanupDelay = Duration.seconds(60)

    @MainActor
    static func insert(_ text: String) async -> Outcome {
        let pasteboard = NSPasteboard.general
        // App đích tại thời điểm có yêu cầu chèn. ⌘V chỉ được gửi nếu app trước vẫn là app này.
        let targetApp = NSWorkspace.shared.frontmostApplication
        let targetPID = targetApp?.processIdentifier
        DebugLog.write("insert target=\(targetApp?.bundleIdentifier ?? "?") pid=\(targetPID ?? -1)")

        // Không gửi được ⌘V: transcript vẫn phải lên clipboard để user tự dán.
        if let reason = copyOnlyReason(targetPID: targetPID) {
            return copyOnlyBeforePaste(text, reason: reason, pasteboard: pasteboard)
        }

        guard let savedItems = AppzPasteboard.snapshot(of: pasteboard) else {
            // Không thể khôi phục trung thực (promised/lazy): tuyệt đối không ghi đè.
            DebugLog.write("insert: clipboard has promised/lazy items, blocked")
            return .blocked("Clipboard đang giữ file tạm, chưa thể dán an toàn. Hãy copy nội dung khác rồi thử lại.")
        }

        guard let marker = AppzPasteboard.writeText(
            text,
            marker: transcriptMarker,
            saving: savedItems,
            to: pasteboard
        ) else {
            DebugLog.write("insert: transcript write failed, clipboard untouched")
            return .blocked("Không ghi được clipboard nên chưa dán được. Hãy thử lại.")
        }

        // Ân hạn ngắn (~50ms) cho phím còn giữ thật; quá hạn đó thì coi là cờ kẹt của
        // phím tắt tổng hợp và xoá ngay thay vì chờ hết 400ms mặc định dùng chung.
        if await !AppzPasteboard.waitForModifiersReleased(pollCount: 5, interval: .milliseconds(10)) {
            // Phím tắt tổng hợp (TapMouse) đôi khi để lại cờ modifier trong session state dù
            // không còn ai giữ. Nếu không xoá, app đích nhận ⌥⌘V thay vì ⌘V và không dán.
            let flags = CGEventSource.flagsState(.combinedSessionState).rawValue
            DebugLog.write("insert: modifiers still held flags=0x\(String(flags, radix: 16)), clearing")
            AppzPasteboard.releaseStuckModifiers()
            // Chờ cờ nhả thật sau khi xoá (thường đọc được ngay) thay vì ngủ cố định 40ms;
            // vẫn không qua được thì giữ nguyên thái độ cũ: không chặn dán vô hạn.
            _ = await AppzPasteboard.waitForModifiersReleased(pollCount: 5, interval: .milliseconds(10))
            let after = CGEventSource.flagsState(.combinedSessionState).rawValue
            DebugLog.write("insert: flags after clearing=0x\(String(after, radix: 16))")
        }

        if let reason = pasteBlockReason(targetPID: targetPID) {
            return keepOnClipboard("aborted before paste: \(reason)", on: pasteboard, changeCount: marker)
        }

        AppzPasteboard.postCommandV()
        // Khôi phục clipboard ở nền sau khi app đích kịp tiêu thụ lệnh dán: kết quả phải về
        // controller ngay để hiện overlay/đo latency tại thời điểm dán, không chờ 600ms.
        // Task thừa hưởng MainActor; clipboard manager ghi đè trong lúc chờ thì `owns`
        // mất dấu và bỏ khôi phục như trước. Task không ai giữ handle nên không bị huỷ.
        Task {
            try? await Task.sleep(for: restoreDelay)
            guard AppzPasteboard.owns(pasteboard, changeCount: marker, marker: transcriptMarker) else {
                DebugLog.write("insert: clipboard replaced after paste, skip restore")
                return
            }
            if !AppzPasteboard.restore(savedItems, to: pasteboard) {
                DebugLog.write("insert: clipboard restore failed after paste")
            }
        }
        return .pasted
    }

    // MARK: - Outcomes

    /// Đường chỉ copy: ghi transcript ngay (kèm snapshot cũ) rồi hẹn xoá sau `cleanupDelay`.
    @MainActor
    private static func copyOnlyBeforePaste(
        _ text: String,
        reason: String,
        pasteboard: NSPasteboard
    ) -> Outcome {
        guard let savedItems = AppzPasteboard.snapshot(of: pasteboard) else {
            DebugLog.write("insert: clipboard has promised/lazy items, blocked")
            return .blocked(
                "Clipboard đang giữ file tạm, chưa thể dán an toàn. "
                    + "Hãy copy nội dung khác rồi thử lại."
            )
        }
        DebugLog.write("insert: copy only before paste (\(reason)) len=\(text.count)")
        return copyOnly(
            text,
            to: pasteboard,
            saving: savedItems,
            needsAccessibility: reason == "no accessibility trust"
        )
    }

    private static func copyOnly(
        _ text: String,
        to pasteboard: NSPasteboard,
        saving savedItems: [NSPasteboardItem],
        needsAccessibility: Bool
    ) -> Outcome {
        guard let marker = AppzPasteboard.writeText(
            text,
            marker: transcriptMarker,
            saving: savedItems,
            to: pasteboard
        ) else {
            DebugLog.write("insert: transcript write failed, clipboard untouched")
            return .blocked("Không ghi được clipboard nên chưa copy được. Hãy thử lại.")
        }
        return keepOnClipboard(
            "copy only",
            on: pasteboard,
            changeCount: marker,
            needsAccessibility: needsAccessibility
        )
    }

    private static func keepOnClipboard(
        _ reason: String,
        on pasteboard: NSPasteboard,
        changeCount: Int,
        needsAccessibility: Bool = false
    ) -> Outcome {
        DebugLog.write("insert: transcript left on clipboard (\(reason))")
        AppzPasteboard.scheduleCleanup(
            of: pasteboard,
            changeCount: changeCount,
            marker: transcriptMarker,
            after: cleanupDelay
        )
        return needsAccessibility ? .copiedOnlyNeedsAccessibility : .copiedOnly
    }

    // MARK: - Paste target

    /// Lý do chỉ copy được: chưa được cấp accessibility, hoặc không có app đích an toàn để dán.
    /// Đọc qua coordinator dùng chung (`DictationPermissions`) với checker trực tiếp,
    /// cùng ngữ nghĩa live như phép kiểm tra quyền trước đây.
    @MainActor
    private static func copyOnlyReason(targetPID: pid_t?) -> String? {
        guard DictationPermissions.shared.accessibilityGranted else { return "no accessibility trust" }
        return pasteBlockReason(targetPID: targetPID)
    }

    /// Lý do không được dán: app đích đã đổi, app trước là chính mình, hoặc đang bật secure event input.
    private static func pasteBlockReason(targetPID: pid_t?) -> String? {
        let frontmost = NSWorkspace.shared.frontmostApplication
        if let frontmost, isSelf(frontmost) {
            return "dictation-z is frontmost"
        }
        if AppzPasteboard.isSecureInputEnabled {
            return "secure event input"
        }
        guard let frontmost else { return "no frontmost app" }
        guard let targetPID else { return "no paste target" }
        if frontmost.processIdentifier != targetPID {
            return "target changed \(targetPID)->\(frontmost.processIdentifier)"
        }
        return nil
    }

    private static func isSelf(_ app: NSRunningApplication) -> Bool {
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            return true
        }
        guard let ownBundle = Bundle.main.bundleIdentifier else { return false }
        return app.bundleIdentifier == ownBundle
    }
}
