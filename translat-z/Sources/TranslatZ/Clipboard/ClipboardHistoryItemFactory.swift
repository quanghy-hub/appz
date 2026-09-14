import AppKit
import CryptoKit
import Foundation

enum ClipboardHistoryItemFactory {
    static func normalizedText(_ rawText: String) -> String? {
        guard !rawText.isEmpty else { return nil }

        var text = rawText
        if text.count > 50000 {
            text = String(text.prefix(50000)) + "\n... (text truncated)"
        }

        return text
    }

    static func textItem(text: String, origin: ClipboardHistoryOrigin) -> ClipboardHistoryItem {
        ClipboardHistoryItem(
            id: UUID(),
            kind: .text,
            origin: origin,
            createdAt: Date(),
            preview: makeTextPreview(text),
            isPinned: false,
            text: text,
            imageFileName: nil,
            imageWidth: nil,
            imageHeight: nil,
            filePath: nil,
            contentHash: textHash(text, origin: origin)
        )
    }

    static func imageItem(image: NSImage, data: Data, fileName: String) -> ClipboardHistoryItem {
        let pixelSize = image.clipboardPixelSize
        return ClipboardHistoryItem(
            id: UUID(),
            kind: .image,
            origin: nil,
            createdAt: Date(),
            preview: "Image \(Int(pixelSize.width))x\(Int(pixelSize.height))",
            isPinned: false,
            text: nil,
            imageFileName: fileName,
            imageWidth: pixelSize.width,
            imageHeight: pixelSize.height,
            filePath: nil,
            contentHash: imageHash(data)
        )
    }

    static func fileItem(path: String, displayName: String, isDirectory: Bool) -> ClipboardHistoryItem {
        let url = URL(fileURLWithPath: path)
        return ClipboardHistoryItem(
            id: UUID(),
            kind: isDirectory ? .folder : .file,
            origin: nil,
            createdAt: Date(),
            preview: displayName.isEmpty ? url.lastPathComponent : displayName,
            isPinned: false,
            text: nil,
            imageFileName: nil,
            imageWidth: nil,
            imageHeight: nil,
            filePath: path,
            contentHash: fileHash(path: path, isDirectory: isDirectory)
        )
    }

    static func textHash(_ text: String, origin: ClipboardHistoryOrigin) -> String {
        contentHash(for: Data(text.utf8), prefix: "text:\(origin.rawValue)")
    }

    static func imageHash(_ data: Data) -> String {
        contentHash(for: data, prefix: "image")
    }

    static func fileHash(path: String, isDirectory: Bool) -> String {
        contentHash(for: Data(path.utf8), prefix: isDirectory ? "folder" : "file")
    }

    private static func makeTextPreview(_ text: String) -> String {
        let collapsed = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        if collapsed.count <= 160 {
            return collapsed
        }

        return String(collapsed.prefix(157)) + "..."
    }

    private static func contentHash(for data: Data, prefix: String) -> String {
        let digest = SHA256.hash(data: data)
        return "\(prefix):" + digest.map { String(format: "%02x", $0) }.joined()
    }
}
