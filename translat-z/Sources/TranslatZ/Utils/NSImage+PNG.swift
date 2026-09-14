import AppKit

extension NSImage {
    /// PNG representation of the image — centralized to avoid duplication across ActionPanel, ClipboardPreviewPanel, UIDebugCompositeRenderer.
    var pngData: Data? {
        if let tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffRepresentation),
           let png = bitmap.representation(using: .png, properties: [:])
        {
            return png
        }

        var rect = NSRect(origin: .zero, size: size)
        guard let cgImage = cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return nil
        }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        bitmap.size = size
        return bitmap.representation(using: .png, properties: [:])
    }

    /// Convenience to write PNG to a URL, throwing on failure.
    func writePNG(to url: URL) throws {
        guard let data = pngData else {
            throw NSError(domain: "NSImagePNG", code: 500, userInfo: [NSLocalizedDescriptionKey: "Failed to generate PNG data"])
        }
        try data.write(to: url, options: .atomic)
    }
}
