import AppKit

enum ClipboardContentPasteboardWriter {
    static func write(_ content: ClipboardContent, to pasteboard: NSPasteboard = .general) {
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
    static func write(_ contents: [ClipboardContent], to pasteboard: NSPasteboard = .general) -> Bool {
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

        if urlItems.count == contents.count {
            pasteboard.clearContents()
            return pasteboard.writeObjects(urlItems.map { $0 as NSURL })
        }

        // Fallback: If mixed, collect all URLs (or write text as string if single text)
        let mixedURLs = contents.compactMap { content -> URL? in
            if case let .fileURL(url, _) = content {
                return url
            }
            return nil
        }
        if !mixedURLs.isEmpty {
            pasteboard.clearContents()
            return pasteboard.writeObjects(mixedURLs.map { $0 as NSURL })
        }

        return false
    }
}
