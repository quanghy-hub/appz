import AppKit
import ImageIO

public enum ClipboardImageThumbnailLoader {
    public static func thumbnail(at imageURL: URL, maxPixelSize: CGFloat) -> NSImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, sourceOptions) else {
            return nil
        }

        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCache: false,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxPixelSize))
        ] as CFDictionary

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else {
            return nil
        }

        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
    }
}

public extension NSImage {
    var clipboardPNGData: Data? {
        pngData
    }

    var clipboardPixelSize: CGSize {
        guard let representation = representations.first else {
            return size
        }

        return CGSize(width: representation.pixelsWide, height: representation.pixelsHigh)
    }
}
