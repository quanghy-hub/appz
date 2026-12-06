import AppKit
import AppzClipboard
import UniformTypeIdentifiers

/// Main-thread pasteboard read captured lazily so image decoding / PNG re-encoding / file inspection can run
/// on a background queue. `NSPasteboard` itself is only touched while building the snapshot on the main thread.
struct PasteboardRawContent: @unchecked Sendable {
    let pngData: Data?
    let tiffData: Data?
    let fileURLString: String?
    let string: String?
    let genericImage: NSImage?

    init?(pasteboard: NSPasteboard) {
        pngData = pasteboard.data(forType: .png)
        tiffData = pasteboard.data(forType: .tiff)
        fileURLString = pasteboard.string(forType: .fileURL)
        string = pasteboard.string(forType: .string)
        genericImage = (pngData == nil && tiffData == nil) ? NSImage(pasteboard: pasteboard) : nil

        guard pngData != nil || tiffData != nil || fileURLString != nil || string != nil || genericImage != nil else {
            return nil
        }
    }

    func makeContent() -> ClipboardContent? {
        // 1. Direct image data (PNG, then TIFF re-encoded as PNG).
        if let pngData, let image = NSImage(data: pngData) {
            return .image(image, pngData)
        }
        if let tiffData, let image = NSImage(data: tiffData) {
            return .image(image, image.pngData)
        }

        // 2. File URLs: image files become images, everything else becomes a file/folder entry.
        if let fileURLString,
           let fileURL = URL(string: fileURLString),
           fileURL.isFileURL
        {
            if let type = try? fileURL.resourceValues(forKeys: [.contentTypeKey]).contentType,
               type.conforms(to: .image),
               let image = NSImage(contentsOf: fileURL)
            {
                return .image(image, image.pngData)
            }

            let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey])
            return .fileURL(fileURL, isDirectory: values?.isDirectory == true)
        }

        // 3. Other pasteboard image representations.
        if let genericImage {
            return .image(genericImage, genericImage.pngData)
        }

        // 4. Plain text.
        if let string, !string.isEmpty {
            return .text(string)
        }

        return nil
    }
}
