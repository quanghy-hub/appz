import AppKit
import AppzClipboard
import UniformTypeIdentifiers

enum PasteboardImageReader {
    static func image(from pasteboard: NSPasteboard) -> (image: NSImage, data: Data?)? {
        resolveImage(in: pasteboard)
    }

    /// Single image-resolution path shared with `PasteboardRawContent`:
    /// PNG, then TIFF re-encoded as PNG, then image files, then any other
    /// pasteboard image representation.
    static func resolveImage(in pasteboard: NSPasteboard) -> (image: NSImage, data: Data?)? {
        guard let raw = PasteboardRawContent(pasteboard: pasteboard) else { return nil }
        return resolveImage(raw: raw)
    }

    static func resolveImage(raw: PasteboardRawContent) -> (image: NSImage, data: Data?)? {
        if let pngData = raw.pngData, let image = NSImage(data: pngData) {
            return (image, pngData)
        }
        if let tiffData = raw.tiffData, let image = NSImage(data: tiffData) {
            return (image, image.pngData)
        }
        if let fileURLString = raw.fileURLString,
           let fileURL = URL(string: fileURLString),
           fileURL.isFileURL,
           let type = try? fileURL.resourceValues(forKeys: [.contentTypeKey]).contentType,
           type.conforms(to: .image),
           let image = NSImage(contentsOf: fileURL)
        {
            return (image, image.pngData)
        }
        if let genericImage = raw.genericImage {
            return (genericImage, genericImage.pngData)
        }
        return nil
    }
}
