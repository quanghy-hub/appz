import AppKit
import AppzClipboard
import UniformTypeIdentifiers

/// Main-thread pasteboard read captured as plain `Data`/strings so image decoding /
/// PNG re-encoding / file inspection can run on a background queue. `NSPasteboard` is
/// only touched while building the snapshot on the main thread, and no `NSImage` is
/// created (or handed across threads) here — image construction stays in the detached
/// `PasteboardImageReader.resolveImage(raw:)` path, which works from the `Data` below.
struct PasteboardRawContent: @unchecked Sendable {
    let pngData: Data?
    let tiffData: Data?
    /// Ảnh ở các định dạng ngoài PNG/TIFF (JPEG/HEIC/WebP/GIF) mà một số app đưa lên
    /// clipboard; chỉ lấy representation đầu tiên có dữ liệu, thứ tự ưu tiên theo mảng dưới.
    let otherImageData: Data?
    let fileURLString: String?
    let string: String?

    private static let otherImageTypes: [NSPasteboard.PasteboardType] = [
        NSPasteboard.PasteboardType(UTType.jpeg.identifier),
        NSPasteboard.PasteboardType(UTType.heic.identifier),
        NSPasteboard.PasteboardType(UTType.webP.identifier),
        NSPasteboard.PasteboardType(UTType.gif.identifier)
    ]

    init?(pasteboard: NSPasteboard) {
        pngData = pasteboard.data(forType: .png)
        tiffData = pasteboard.data(forType: .tiff)
        otherImageData = Self.otherImageTypes.lazy.compactMap { pasteboard.data(forType: $0) }.first
        fileURLString = pasteboard.string(forType: .fileURL)
        string = pasteboard.string(forType: .string)

        guard pngData != nil || tiffData != nil || otherImageData != nil || fileURLString != nil || string != nil else {
            return nil
        }
    }

    func makeContent() -> ClipboardContent? {
        // A copied file (e.g. a PDF in Finder, whose pasteboard also carries an icon
        // PNG) is a file item, never the icon image.
        if let resolvedFile = fileURLContent() {
            return resolvedFile
        }

        // Text wins over an accompanying image representation; images are only
        // classified as images when there is no usable text.
        if let string, !string.isEmpty {
            return .text(string)
        }

        if let resolved = PasteboardImageReader.resolveImage(raw: self) {
            return .image(resolved.image, resolved.data)
        }

        return nil
    }

    private func fileURLContent() -> ClipboardContent? {
        guard let fileURLString,
              let fileURL = URL(string: fileURLString),
              fileURL.isFileURL
        else { return nil }
        let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey])
        return .fileURL(fileURL, isDirectory: values?.isDirectory == true)
    }
}
