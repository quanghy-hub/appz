import AppzClipboard
import Foundation

enum ClipboardHistoryRowFormatter {
    static let maxUnbrokenLength = 80
    static let truncatedLength = 77

    static func isLongText(text: String?, preview: String) -> Bool {
        let source = text ?? preview
        return source.prefix(maxUnbrokenLength + 1).count > maxUnbrokenLength
    }

    static func isLongText(for item: ClipboardHistoryItem) -> Bool {
        isLongText(text: item.text, preview: item.preview)
    }

    static func displayText(for item: ClipboardHistoryItem) -> String {
        guard item.kind == .text else { return item.preview }
        let source = item.text ?? item.preview
        if source.prefix(maxUnbrokenLength + 1).count <= maxUnbrokenLength {
            return source
        }
        return String(source.prefix(truncatedLength)) + "..."
    }
}
