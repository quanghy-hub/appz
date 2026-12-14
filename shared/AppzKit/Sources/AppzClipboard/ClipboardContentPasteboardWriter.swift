import AppKit
import Foundation

public enum ClipboardContentPasteboardWriter {
    /// Marker (same one dictation insertion uses) so other clipboard monitors/sync
    /// services ignore copies we write ourselves (OCR/translated/history pastes).
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private static func markTransient(_ item: NSPasteboardItem) {
        item.setData(Data(), forType: transientType)
    }

    private static func fileURLItem(_ url: URL) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        markTransient(item)
        return item
    }

    public static func write(_ content: ClipboardContent, to pasteboard: NSPasteboard = .appGeneral) {
        pasteboard.clearContents()

        switch content {
        case let .text(text):
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            markTransient(item)
            pasteboard.writeObjects([item])
        case let .image(image, data):
            let item = NSPasteboardItem()
            let pngData = data ?? image.pngData
            if let pngData {
                item.setData(pngData, forType: .png)
            }
            if let tiffData = image.tiffRepresentation {
                item.setData(tiffData, forType: .tiff)
            }
            markTransient(item)
            pasteboard.writeObjects([item])
        case let .fileURL(url, _):
            pasteboard.writeObjects([fileURLItem(url)])
        }
    }

    @discardableResult
    public static func write(_ contents: [ClipboardContent], to pasteboard: NSPasteboard = .appGeneral) -> Bool {
        guard !contents.isEmpty else { return false }
        if contents.count == 1 {
            write(contents[0], to: pasteboard)
            return true
        }

        let textItems = contents.compactMap { content -> String? in
            if case let .text(str) = content {
                return str
            }
            return nil
        }

        if textItems.count == contents.count {
            let combinedText = textItems.joined(separator: "\n\n")
            write(.text(combinedText), to: pasteboard)
            return true
        }

        let urlItems = contents.compactMap { content -> URL? in
            if case let .fileURL(url, _) = content {
                return url
            }
            return nil
        }

        let imageItems = contents.compactMap { content -> (NSImage, Data?)? in
            if case let .image(image, data) = content {
                return (image, data)
            }
            return nil
        }

        if urlItems.count == contents.count {
            pasteboard.clearContents()
            return pasteboard.writeObjects(urlItems.map { fileURLItem($0) })
        }

        if imageItems.count == contents.count {
            return false
        }

        let item = NSPasteboardItem()
        var hasRepresentation = false

        if !textItems.isEmpty {
            let combinedText = textItems.joined(separator: "\n\n")
            item.setString(combinedText, forType: .string)
            hasRepresentation = true
        }

        if let firstImage = imageItems.first {
            let pngData = firstImage.1 ?? firstImage.0.pngData
            if let pngData {
                item.setData(pngData, forType: .png)
                hasRepresentation = true
            }
            if let tiffData = firstImage.0.tiffRepresentation {
                item.setData(tiffData, forType: .tiff)
                hasRepresentation = true
            }
        }

        if let firstURL = urlItems.first {
            item.setString(firstURL.absoluteString, forType: .fileURL)
            hasRepresentation = true
        }

        guard hasRepresentation else { return false }

        markTransient(item)
        pasteboard.clearContents()
        if urlItems.count > 1 {
            var objects: [NSPasteboardWriting] = [item]
            for url in urlItems.dropFirst() {
                objects.append(fileURLItem(url))
            }
            return pasteboard.writeObjects(objects)
        } else {
            return pasteboard.writeObjects([item])
        }
    }
}
