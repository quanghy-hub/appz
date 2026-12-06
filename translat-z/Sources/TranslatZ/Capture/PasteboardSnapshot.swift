import AppKit
import AppzClipboard

struct PasteboardSnapshot {
    private let pasteboard: NSPasteboard
    private let items: [NSPasteboardItem]

    init(pasteboard: NSPasteboard = .appGeneral) {
        self.pasteboard = pasteboard
        items = pasteboard.pasteboardItems?.map(Self.copyItem) ?? []
    }

    func restore() {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        pasteboard.writeObjects(items)
    }

    private static func copyItem(_ item: NSPasteboardItem) -> NSPasteboardItem {
        let newItem = NSPasteboardItem()
        for type in item.types {
            if let data = item.data(forType: type) {
                newItem.setData(data, forType: type)
            }
        }
        return newItem
    }
}
