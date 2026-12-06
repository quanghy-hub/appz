import AppKit

public enum ClipboardContentPasteboardWriter {
    public static func write(_ content: ClipboardContent, to pasteboard: NSPasteboard = .appGeneral) {
        pasteboard.clearContents()

        switch content {
        case let .text(text):
            pasteboard.setString(text, forType: .string)
        case let .image(image, data):
            let item = NSPasteboardItem()
            let pngData = data ?? image.pngData
            if let pngData {
                item.setData(pngData, forType: .png)
            }
            if let tiffData = image.tiffRepresentation {
                item.setData(tiffData, forType: .tiff)
            }
            pasteboard.writeObjects([item])
        case let .fileURL(url, _):
            pasteboard.writeObjects([url as NSURL])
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
            return pasteboard.writeObjects(urlItems.map { $0 as NSURL })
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
            let pngData = firstImage.1 ?? firstImage.0.clipboardPNGData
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

        pasteboard.clearContents()
        if urlItems.count > 1 {
            var objects: [NSPasteboardWriting] = [item]
            for url in urlItems.dropFirst() {
                objects.append(url as NSURL)
            }
            return pasteboard.writeObjects(objects)
        } else {
            return pasteboard.writeObjects([item])
        }
    }
}
