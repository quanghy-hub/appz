import AppKit
import ApplicationServices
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
    private static let transcriptType = NSPasteboard.PasteboardType("com.best.dictationz.transcript")
    private static let transcriptMarker = "1"
    private static let restoreDelay = Duration.milliseconds(600)
    /// Khi user phải tự dán, transcript chỉ được nằm trên clipboard tối đa 60 s.
    private static let cleanupDelay = Duration.seconds(60)
    private static let modifierPollCount = 40
    private static let modifierPollInterval = Duration.milliseconds(10)
    private static let keyV: CGKeyCode = 9
    /// Device bit của phím Command bên trái trong `CGEventFlags`: thiếu nó, app đích trên layout
    /// không phải QWERTY có thể không nhận ra ⌘V.
    private static let leftCommandDeviceBit: UInt64 = 0x8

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

        guard let savedItems = snapshot(of: pasteboard) else {
            // Không thể khôi phục trung thực (promised/lazy): tuyệt đối không ghi đè.
            DebugLog.write("insert: clipboard has promised/lazy items, blocked")
            return .blocked("Clipboard đang giữ file tạm, chưa thể dán an toàn. Hãy copy nội dung khác rồi thử lại.")
        }

        guard let marker = writeTranscript(text, to: pasteboard, saving: savedItems) else {
            DebugLog.write("insert: transcript write failed, clipboard untouched")
            return .blocked("Không ghi được clipboard nên chưa dán được. Hãy thử lại.")
        }

        if await !waitForModifiersReleased() {
            // Phím tắt tổng hợp (TapMouse) đôi khi để lại cờ modifier trong session state dù
            // không còn ai giữ. Nếu không xoá, app đích nhận ⌥⌘V thay vì ⌘V và không dán.
            let flags = CGEventSource.flagsState(.combinedSessionState).rawValue
            DebugLog.write("insert: modifiers still held flags=0x\(String(flags, radix: 16)), clearing")
            releaseStuckModifiers()
            try? await Task.sleep(for: .milliseconds(40))
            let after = CGEventSource.flagsState(.combinedSessionState).rawValue
            DebugLog.write("insert: flags after clearing=0x\(String(after, radix: 16))")
        }

        if let reason = pasteBlockReason(targetPID: targetPID) {
            return keepOnClipboard("aborted before paste: \(reason)", on: pasteboard, changeCount: marker)
        }

        postCommandV()
        // Chờ không thể cancel: task bị cancel thì `try? await Task.sleep` trả về ngay và clipboard
        // bị khôi phục đúng lúc app đích còn đang dán.
        await Task.detached { try? await Task.sleep(for: restoreDelay) }.value
        // Clipboard manager thường ghi lại nội dung và làm mất dấu: lúc đó không được khôi phục.
        guard ownsTranscript(on: pasteboard, changeCount: marker) else {
            DebugLog.write("insert: clipboard replaced after paste, skip restore")
            return .pasted
        }
        restore(savedItems, to: pasteboard)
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
        guard let savedItems = snapshot(of: pasteboard) else {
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
        guard let marker = writeTranscript(text, to: pasteboard, saving: savedItems) else {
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
        scheduleCleanup(of: pasteboard, changeCount: changeCount)
        return needsAccessibility ? .copiedOnlyNeedsAccessibility : .copiedOnly
    }

    // MARK: - Paste target

    /// Lý do chỉ copy được: chưa được cấp accessibility, hoặc không có app đích an toàn để dán.
    private static func copyOnlyReason(targetPID: pid_t?) -> String? {
        guard AXIsProcessTrusted() else { return "no accessibility trust" }
        return pasteBlockReason(targetPID: targetPID)
    }

    /// Lý do không được dán: app đích đã đổi, app trước là chính mình, hoặc đang bật secure event input.
    /// Chèn thẳng qua Accessibility: không clipboard, không ⌘V, không phụ thuộc modifier.
    private static func pasteBlockReason(targetPID: pid_t?) -> String? {
        let frontmost = NSWorkspace.shared.frontmostApplication
        if let frontmost, isSelf(frontmost) {
            return "dictation-z is frontmost"
        }
        if IsSecureEventInputEnabled() {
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

    // MARK: - Clipboard

    /// Copy dữ liệu ra item mới: item gốc vẫn thuộc pasteboard cũ, ghi lại sẽ throw.
    /// Trả nil khi không thể khôi phục trung thực (promised/lazy item hoặc type không đọc được):
    /// thà không dán còn hơn xoá mất clipboard của user.
    static func snapshot(of pasteboard: NSPasteboard) -> [NSPasteboardItem]? {
        guard let items = pasteboard.pasteboardItems else { return [] }
        var copies: [NSPasteboardItem] = []
        for item in items {
            let copy = NSPasteboardItem()
            var hasData = false
            for type in item.types {
                if isPromiseType(type) {
                    return nil
                }
                guard let data = item.data(forType: type) else {
                    return nil
                }
                copy.setData(data, forType: type)
                hasData = true
            }
            guard hasData else { return nil }
            copies.append(copy)
        }
        return copies
    }

    private static func isPromiseType(_ type: NSPasteboard.PasteboardType) -> Bool {
        let value = type.rawValue.lowercased()
        return value.contains("promise") || value.contains("promised")
    }

    /// Ghi transcript (kèm dấu riêng), trả `changeCount` ngay sau khi ghi để chứng minh clipboard
    /// vẫn là bản của mình. `writeObjects` tự thay nội dung clipboard; nếu ghi hỏng thì trả lại bản cũ.
    private static func writeTranscript(
        _ text: String,
        to pasteboard: NSPasteboard,
        saving savedItems: [NSPasteboardItem]
    ) -> Int? {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString(transcriptMarker, forType: transcriptType)
        // macOS 27: writeObjects không còn tự clear, sẽ trả false nếu clipboard đang có dữ liệu.
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else {
            DebugLog.write("insert: writeObjects failed, restoring snapshot")
            restore(savedItems, to: pasteboard)
            return nil
        }
        return pasteboard.changeCount
    }

    private static func isTranscript(on pasteboard: NSPasteboard) -> Bool {
        guard let data = pasteboard.data(forType: transcriptType) else { return false }
        return String(data: data, encoding: .utf8) == transcriptMarker
    }

    /// Chỉ khôi phục khi clipboard vẫn đúng là bản mình ghi: `changeCount` không đổi và còn dấu.
    /// Nếu user đã copy thứ khác thì để nguyên.
    private static func ownsTranscript(on pasteboard: NSPasteboard, changeCount: Int) -> Bool {
        pasteboard.changeCount == changeCount && isTranscript(on: pasteboard)
    }

    /// Giữ nguyên object item (kể cả lazy/promised type) và ghi lại chính chúng.
    private static func restore(_ savedItems: [NSPasteboardItem], to pasteboard: NSPasteboard) {
        _ = pasteboard.clearContents()
        guard !savedItems.isEmpty else { return }
        guard pasteboard.writeObjects(savedItems) else {
            DebugLog.write("insert: restore failed items=\(savedItems.count)")
            return
        }
        DebugLog.write("insert: clipboard restored items=\(savedItems.count)")
    }

    /// Xoá transcript sau `cleanupDelay` nếu clipboard vẫn là bản mình ghi:
    /// không để transcript nằm trên clipboard mãi. Chỉ giữ tên bảng tạm nên không cần MainActor.
    private static func scheduleCleanup(of pasteboard: NSPasteboard, changeCount: Int) {
        let name = pasteboard.name.rawValue
        Task.detached {
            try? await Task.sleep(for: cleanupDelay)
            let target = NSPasteboard(name: NSPasteboard.Name(name))
            guard ownsTranscript(on: target, changeCount: changeCount) else { return }
            target.clearContents()
            DebugLog.write("insert: transcript cleared from clipboard")
        }
    }

    // MARK: - Keyboard

    /// `false` khi modifier vẫn còn giữ sau khi chờ: khi đó caller xoá cờ trước khi ⌘V.
    private static func waitForModifiersReleased() async -> Bool {
        let relevant: CGEventFlags = [
            .maskCommand, .maskShift, .maskAlternate, .maskControl, .maskSecondaryFn
        ]
        for _ in 0 ..< modifierPollCount {
            if CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: relevant) {
                return true
            }
            try? await Task.sleep(for: modifierPollInterval)
        }
        return CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: relevant)
    }

    /// TapMouse bơm ⌥⌘ bằng event có flags nhưng không gửi keyUp cho modifier, nên session
    /// state vẫn giữ cờ. Gửi flagsChanged rỗng cho cả hai phím mỗi bên để nhả cờ.
    private static func releaseStuckModifiers() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let modifierKeyCodes: [CGKeyCode] = [54, 55, 56, 58, 59, 60, 61, 62]
        for keyCode in modifierKeyCodes {
            guard let event = CGEvent(source: source) else { continue }
            event.type = .flagsChanged
            event.setIntegerValueField(.keyboardEventKeycode, value: Int64(keyCode))
            event.flags = []
            event.post(tap: .cghidEventTap)
        }
    }

    /// Bản gốc đã chạy đúng: chỉ V down/up với flags ⌘. Chuỗi Command down/up và unicode
    /// từng làm một số app bỏ qua cú dán.
    private static func postCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: true),
              let upEvent = CGEvent(keyboardEventSource: source, virtualKey: keyV, keyDown: false)
        else { return }
        down.flags = .maskCommand
        upEvent.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        upEvent.post(tap: .cghidEventTap)
    }
}
