import AppKit
import AppzClipboard
import UniformTypeIdentifiers

enum PasteboardImageReader {
    static func image(from pasteboard: NSPasteboard) -> (image: NSImage, data: Data?)? {
        if let pngData = pasteboard.data(forType: .png),
           let image = NSImage(data: pngData)
        {
            return (image, pngData)
        }

        if let tiffData = pasteboard.data(forType: .tiff),
           let image = NSImage(data: tiffData)
        {
            return (image, image.pngData)
        }

        if let urlString = pasteboard.string(forType: .fileURL),
           let fileURL = URL(string: urlString),
           fileURL.isFileURL,
           let type = try? fileURL.resourceValues(forKeys: [.contentTypeKey]).contentType,
           type.conforms(to: .image),
           let image = NSImage(contentsOf: fileURL)
        {
            return (image, image.pngData)
        }

        if let image = NSImage(pasteboard: pasteboard) {
            return (image, image.pngData)
        }

        return nil
    }
}
