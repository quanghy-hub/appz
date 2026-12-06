import AppKit
import Carbon.HIToolbox

/// Dấu ghi kèm nội dung để biết clipboard vẫn là bản của mình.
public struct AppzPasteboardMarker: Sendable, Equatable {
    public let type: NSPasteboard.PasteboardType
    public let value: String

    public init(type: NSPasteboard.PasteboardType, value: String) {
        self.type = type
        self.value = value
    }
}

/// Thao tác clipboard và bàn phím dùng chung: snapshot/restore an toàn, ghi có marker,
/// chờ modifier nhả, post ⌘V.
public enum AppzPasteboard {
    // MARK: - Snapshot

    /// Copy dữ liệu ra item mới: item gốc vẫn thuộc pasteboard cũ, ghi lại sẽ throw.
    /// Trả nil khi không thể khôi phục trung thực (promised/lazy item hoặc type không đọc được):
    /// thà không dán còn hơn xoá mất clipboard của user.
    public static func snapshot(of pasteboard: NSPasteboard = .general) -> [NSPasteboardItem]? {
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

    public static func isPromiseType(_ type: NSPasteboard.PasteboardType) -> Bool {
        let value = type.rawValue.lowercased()
        return value.contains("promise") || value.contains("promised")
    }

    /// Ghi lại snapshot. Clear trước vì `writeObjects` trên macOS 27 không còn tự clear.
    @discardableResult
    public static func restore(_ savedItems: [NSPasteboardItem], to pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        guard !savedItems.isEmpty else { return true }
        return pasteboard.writeObjects(savedItems)
    }

    // MARK: - Write

    /// Ghi text kèm marker; trả `changeCount` để chứng minh clipboard vẫn là bản của mình.
    /// Ghi hỏng thì khôi phục snapshot và trả nil.
    public static func writeText(
        _ text: String,
        marker: AppzPasteboardMarker? = nil,
        saving savedItems: [NSPasteboardItem],
        to pasteboard: NSPasteboard = .general
    ) -> Int? {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if let marker {
            item.setString(marker.value, forType: marker.type)
        }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else {
            restore(savedItems, to: pasteboard)
            return nil
        }
        return pasteboard.changeCount
    }

    public static func hasMarker(_ marker: AppzPasteboardMarker, on pasteboard: NSPasteboard = .general) -> Bool {
        guard let data = pasteboard.data(forType: marker.type) else { return false }
        return String(data: data, encoding: .utf8) == marker.value
    }

    /// Chỉ true khi clipboard vẫn đúng bản mình ghi: `changeCount` không đổi và còn marker.
    public static func owns(
        _ pasteboard: NSPasteboard = .general,
        changeCount: Int,
        marker: AppzPasteboardMarker? = nil
    ) -> Bool {
        guard pasteboard.changeCount == changeCount else { return false }
        guard let marker else { return true }
        return hasMarker(marker, on: pasteboard)
    }

    /// Xoá nội dung sau delay nếu clipboard vẫn là bản mình ghi.
    public static func scheduleCleanup(
        of pasteboard: NSPasteboard = .general,
        changeCount: Int,
        marker: AppzPasteboardMarker? = nil,
        after delay: Duration = .seconds(60)
    ) {
        let name = pasteboard.name.rawValue
        Task.detached {
            try? await Task.sleep(for: delay)
            let target = NSPasteboard(name: NSPasteboard.Name(name))
            guard owns(target, changeCount: changeCount, marker: marker) else { return }
            target.clearContents()
        }
    }

    // MARK: - Keyboard

    /// `false` khi modifier vẫn còn giữ sau khi chờ: caller nên xoá cờ trước khi ⌘V.
    public static func waitForModifiersReleased(
        pollCount: Int = 40,
        interval: Duration = .milliseconds(10)
    ) async -> Bool {
        let relevant: CGEventFlags = [
            .maskCommand, .maskShift, .maskAlternate, .maskControl, .maskSecondaryFn
        ]
        for _ in 0 ..< pollCount {
            if CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: relevant) {
                return true
            }
            try? await Task.sleep(for: interval)
        }
        return CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: relevant)
    }

    /// Phím tắt tổng hợp đôi khi để lại cờ modifier dù không còn ai giữ: gửi flagsChanged rỗng.
    public static func releaseStuckModifiers() {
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

    /// V down/up với flags ⌘ tại HID tap. Giữ đúng bản gốc: chuỗi Command down/up từng làm app đích bỏ qua.
    public static func postCommandV(keyCode: CGKeyCode = 9) {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let upEvent = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else { return }
        down.flags = .maskCommand
        upEvent.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        upEvent.post(tap: .cghidEventTap)
    }

    // MARK: - Security

    public static var isSecureInputEnabled: Bool {
        IsSecureEventInputEnabled()
    }
}
