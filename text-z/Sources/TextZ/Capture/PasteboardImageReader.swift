import AppKit
import AppzClipboard
import ImageIO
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
        // JPEG/HEIC/WebP/GIF: decode qua ImageIO để bake luôn EXIF orientation, nếu không
        // ảnh chụp từ điện thoại sẽ nằm ngang khi hiển thị và OCR đọc sai hướng.
        if let otherImageData = raw.otherImageData,
           let image = orientedImage(from: otherImageData) ?? NSImage(data: otherImageData)
        {
            return (image, image.pngData)
        }
        if let fileURLString = raw.fileURLString,
           let fileURL = URL(string: fileURLString),
           fileURL.isFileURL,
           let type = try? fileURL.resourceValues(forKeys: [.contentTypeKey]).contentType,
           type.conforms(to: .image),
           let data = try? Data(contentsOf: fileURL),
           let image = orientedImage(from: data) ?? NSImage(data: data)
        {
            return (image, image.pngData)
        }
        return nil
    }

    /// Giải mã bằng thumbnail transform của ImageIO: áp EXIF orientation vào pixel và
    /// giữ nguyên độ phân giải gốc (max pixel size = cạnh lớn nhất của ảnh).
    private static func orientedImage(from data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width.intValue, height.intValue)
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
