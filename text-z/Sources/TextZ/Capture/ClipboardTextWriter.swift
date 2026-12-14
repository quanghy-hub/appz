import AppKit
import AppzClipboard
import Foundation

/// Single plain-text clipboard write: clear the pasteboard, then set the string as
/// `.string`, marked `org.nspasteboard.TransientType` (the same marker dictation
/// insertion uses) so other clipboard monitors/sync services ignore our own
/// OCR/translated copies. Returns the `writeObjects` result (many callers ignore it).
enum ClipboardTextWriter {
    @discardableResult
    static func write(_ text: String, to pasteboard: NSPasteboard = .appGeneral) -> Bool {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }
}
