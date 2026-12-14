import AppKit
import AppzClipboard

struct PasteboardSnapshot {
    private let pasteboard: NSPasteboard
    private let items: [NSPasteboardItem]

    /// False when the snapshot cannot faithfully restore the pasteboard: an item is
    /// promised/lazy, has a type whose data cannot be read, or has no types at all.
    /// Callers must abort the borrow (without clearing) instead of destroying content
    /// they cannot put back.
    let isComplete: Bool

    init(pasteboard: NSPasteboard = .appGeneral) {
        self.pasteboard = pasteboard
        var complete = true
        var copies: [NSPasteboardItem] = []
        for item in pasteboard.pasteboardItems ?? [] {
            if item.types.isEmpty {
                complete = false
            }
            let copy = NSPasteboardItem()
            for type in item.types {
                if Self.isPromiseType(type) {
                    // Never force promised data just to snapshot it.
                    complete = false
                    continue
                }
                if let data = item.data(forType: type) {
                    copy.setData(data, forType: type)
                } else {
                    complete = false
                }
            }
            copies.append(copy)
        }
        items = copies
        isComplete = complete
    }

    func restore() {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        pasteboard.writeObjects(items)
    }

    private static func isPromiseType(_ type: NSPasteboard.PasteboardType) -> Bool {
        let value = type.rawValue.lowercased()
        return value.contains("promise") || value.contains("promised")
    }
}
