import AppKit
import Carbon.HIToolbox

/// Dấu ghi kèm nội dung để biết clipboard vẫn là bản của mình.
public struct AppzPasteboardMarker: Sendable, Equatable {
    public let type: NSPasteboard.PasteboardType
    public let value: String
    /// Type phụ ghi kèm (data rỗng) trên cùng item, vd `org.nspasteboard.TransientType`
    /// để clipboard manager bỏ qua nội dung này.
    public let extraTypes: [NSPasteboard.PasteboardType]

    public init(
        type: NSPasteboard.PasteboardType,
        value: String,
        extraTypes: [NSPasteboard.PasteboardType] = []
    ) {
        self.type = type
        self.value = value
        self.extraTypes = extraTypes
    }
}

/// Snapshot clipboard kèm `changeCount` chụp cùng thời điểm: caller đối chiếu
/// trước mỗi lần ghi để biết clipboard có bị thay đổi ở giữa hay không.
public struct AppzPasteboardSnapshot {
    public let items: [NSPasteboardItem]
    public let changeCount: Int

    public init(items: [NSPasteboardItem], changeCount: Int) {
        self.items = items
        self.changeCount = changeCount
    }
}

/// Thao tác clipboard và bàn phím dùng chung: snapshot/restore an toàn, ghi có marker,
/// chờ modifier nhả, post ⌘V.
public enum AppzPasteboard {
    /// Kết quả ghi text có kiểm tra `changeCount` kỳ vọng.
    public enum WriteTextResult: Equatable, Sendable {
        /// Đã ghi; giá trị là `changeCount` mới của clipboard.
        case written(changeCount: Int)
        /// Clipboard đã thay đổi so với kỳ vọng: không đụng vào gì cả.
        case changedExternally
        /// Ghi thất bại (đã cố khôi phục snapshot).
        case failed
    }

    /// Kết quả restore có kiểm tra quyền sở hữu nguyên tử.
    public enum RestoreIfOwnedResult: Equatable, Sendable {
        case restored
        /// Clipboard không còn là bản của caller: không đụng vào gì cả.
        case notOwned
        case failed
    }

    // MARK: - Snapshot

    /// Copy dữ liệu ra item mới: item gốc vẫn thuộc pasteboard cũ, ghi lại sẽ throw.
    /// Trả nil khi không thể khôi phục trung thực (promised/lazy item hoặc type không đọc được):
    /// thà không dán còn hơn xoá mất clipboard của user.
    public static func snapshot(of pasteboard: NSPasteboard = .general) -> [NSPasteboardItem]? {
        snapshotItems(of: pasteboard)
    }

    /// Snapshot kèm `changeCount`: chụp count trước khi đọc dữ liệu và chỉ chấp nhận
    /// kết quả khi count không đổi trong lúc đọc (thử lại một lần nếu clipboard
    /// dao động đúng lúc đọc). Trả nil khi không khôi phục trung thực được.
    public static func snapshotWithChangeCount(
        of pasteboard: NSPasteboard = .general
    ) -> AppzPasteboardSnapshot? {
        for _ in 0 ..< 2 {
            let changeCount = pasteboard.changeCount
            guard let items = snapshotItems(of: pasteboard) else { return nil }
            if pasteboard.changeCount == changeCount {
                return AppzPasteboardSnapshot(items: items, changeCount: changeCount)
            }
        }
        return nil
    }

    private static func snapshotItems(of pasteboard: NSPasteboard) -> [NSPasteboardItem]? {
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

    static func isPromiseType(_ type: NSPasteboard.PasteboardType) -> Bool {
        let value = type.rawValue.lowercased()
        return value.contains("promise") || value.contains("promised")
    }

    /// Ghi một cụm item trong một bước duy nhất (clear + write liên tiếp,
    /// không điểm treo nào ở giữa để nội dung khác chen vào).
    private static func writeItems(
        _ items: [NSPasteboardItem],
        to pasteboard: NSPasteboard
    ) -> Bool {
        pasteboard.clearContents()
        guard !items.isEmpty else { return true }
        return pasteboard.writeObjects(items)
    }

    /// Ghi lại snapshot. Clear trước vì `writeObjects` trên macOS 27 không còn tự clear.
    @discardableResult
    public static func restore(_ savedItems: [NSPasteboardItem], to pasteboard: NSPasteboard = .general) -> Bool {
        writeItems(savedItems, to: pasteboard)
    }

    /// Restore nguyên tử: kiểm tra clipboard vẫn là bản của mình (`changeCount`
    /// không đổi và còn marker) rồi ghi snapshot ngay trong cùng một bước đồng bộ,
    /// không có khoảng trống cho một lần copy khác chen vào giữa check và write.
    public static func restoreIfOwned(
        _ savedItems: [NSPasteboardItem],
        to pasteboard: NSPasteboard = .general,
        changeCount: Int,
        marker: AppzPasteboardMarker? = nil
    ) -> RestoreIfOwnedResult {
        guard owns(pasteboard, changeCount: changeCount, marker: marker) else {
            return .notOwned
        }
        return writeItems(savedItems, to: pasteboard) ? .restored : .failed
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
        switch writeTextIfUnchanged(
            text,
            marker: marker,
            expectedChangeCount: nil,
            saving: savedItems,
            to: pasteboard
        ) {
        case let .written(changeCount):
            changeCount
        case .changedExternally, .failed:
            nil
        }
    }

    /// Ghi text kèm marker chỉ khi `changeCount` còn đúng giá trị kỳ vọng
    /// (clipboard chưa bị ai thay đổi kể từ khi chụp snapshot/counter của mình).
    /// Đổi rồi thì trả `.changedExternally` mà không đụng vào clipboard.
    /// Ghi hỏng thì khôi phục snapshot (chỉ khi clipboard vẫn ở trạng thái
    /// mình vừa clear) và trả `.failed`.
    public static func writeTextIfUnchanged(
        _ text: String,
        marker: AppzPasteboardMarker? = nil,
        expectedChangeCount: Int? = nil,
        saving savedItems: [NSPasteboardItem],
        to pasteboard: NSPasteboard = .general
    ) -> WriteTextResult {
        if let expectedChangeCount, pasteboard.changeCount != expectedChangeCount {
            return .changedExternally
        }
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if let marker {
            item.setString(marker.value, forType: marker.type)
            for extraType in marker.extraTypes {
                item.setData(Data(), forType: extraType)
            }
        }
        let clearedChangeCount = pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else {
            if pasteboard.changeCount == clearedChangeCount {
                _ = writeItems(savedItems, to: pasteboard)
            }
            return .failed
        }
        return .written(changeCount: pasteboard.changeCount)
    }

    static func hasMarker(_ marker: AppzPasteboardMarker, on pasteboard: NSPasteboard = .general) -> Bool {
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
        // NSPasteboard chỉ an toàn trên main actor; task detached chạm vào nó là race với AppKit.
        Task { @MainActor in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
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
        let modifierKeyCodes: [CGKeyCode] = [54, 55, 56, 58, 59, 60, 61, 62, 63]
        for keyCode in modifierKeyCodes {
            guard let event = CGEvent(source: source) else { continue }
            event.type = .flagsChanged
            event.setIntegerValueField(.keyboardEventKeycode, value: Int64(keyCode))
            event.flags = []
            event.post(tap: .cghidEventTap)
        }
    }

    /// Posts a key down/up pair with `flags` at `tap` from a fresh source in `source` state.
    /// - Returns: `false` when either CGEvent could not be created.
    @discardableResult
    public static func postKey(
        keyCode: CGKeyCode = 9,
        flags: CGEventFlags,
        source: CGEventSourceStateID = .combinedSessionState,
        tap: CGEventTapLocation = .cghidEventTap
    ) -> Bool {
        let eventSource = CGEventSource(stateID: source)
        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true),
              let upEvent = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false)
        else { return false }
        down.flags = flags
        upEvent.flags = flags
        down.post(tap: tap)
        upEvent.post(tap: tap)
        return true
    }

    /// V down/up với flags ⌘ tại HID tap. Giữ đúng bản gốc: chuỗi Command down/up từng làm app đích bỏ qua.
    @discardableResult
    public static func postCommandV(keyCode: CGKeyCode = 9) -> Bool {
        postKey(keyCode: keyCode, flags: .maskCommand)
    }

    // MARK: - Security

    public static var isSecureInputEnabled: Bool {
        IsSecureEventInputEnabled()
    }
}
