import AppKit

public extension NSImage {
    /// PNG representation of the image — centralized to avoid duplication across the apps and the clipboard store.
    var pngData: Data? {
        var rect = NSRect(origin: .zero, size: size)
        if let cgImage = cgImage(forProposedRect: &rect, context: nil, hints: nil) {
            let bitmap = NSBitmapImageRep(cgImage: cgImage)
            bitmap.size = size
            if let png = bitmap.representation(using: .png, properties: [:]) {
                return png
            }
        }

        if let tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffRepresentation),
           let png = bitmap.representation(using: .png, properties: [:])
        {
            return png
        }

        return nil
    }
}
