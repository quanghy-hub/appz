import AppKit
import CryptoKit
import Foundation

public enum ClipboardHistoryItemFactory {
    public static func normalizedText(_ rawText: String) -> String? {
        guard !rawText.isEmpty else { return nil }

        if rawText.count > 50000 {
            return String(rawText.prefix(50000))
        }

        return rawText
    }

    public static func textItem(text rawText: String, origin: ClipboardHistoryOrigin, isTruncated: Bool? = nil) -> ClipboardHistoryItem {
        let text: String
        let truncated: Bool
        if let isTruncated {
            text = rawText
            truncated = isTruncated
        } else {
            text = normalizedText(rawText) ?? rawText
            truncated = rawText.count > 50000
        }
        return ClipboardHistoryItem(
            id: UUID(),
            kind: .text,
            origin: origin,
            createdAt: Date(),
            lastUsedAt: nil,
            preview: makeTextPreview(text),
            isPinned: false,
            text: text,
            imageFileName: nil,
            imageWidth: nil,
            imageHeight: nil,
            filePath: nil,
            contentHash: textHash(text, origin: origin),
            isTruncated: truncated
        )
    }

    public static func imageItem(image: NSImage, data: Data, fileName: String) -> ClipboardHistoryItem {
        let pixelSize = image.clipboardPixelSize
        return ClipboardHistoryItem(
            id: UUID(),
            kind: .image,
            origin: nil,
            createdAt: Date(),
            lastUsedAt: nil,
            preview: "Image \(Int(pixelSize.width))x\(Int(pixelSize.height))",
            isPinned: false,
            text: nil,
            imageFileName: fileName,
            imageWidth: pixelSize.width,
            imageHeight: pixelSize.height,
            filePath: nil,
            contentHash: imageHash(data),
            isTruncated: false
        )
    }

    public static func fileItem(path: String, displayName: String, isDirectory: Bool) -> ClipboardHistoryItem {
        let url = URL(fileURLWithPath: path)
        return ClipboardHistoryItem(
            id: UUID(),
            kind: isDirectory ? .folder : .file,
            origin: nil,
            createdAt: Date(),
            lastUsedAt: nil,
            preview: displayName.isEmpty ? url.lastPathComponent : displayName,
            isPinned: false,
            text: nil,
            imageFileName: nil,
            imageWidth: nil,
            imageHeight: nil,
            filePath: path,
            contentHash: fileHash(path: path, isDirectory: isDirectory),
            isTruncated: false
        )
    }

    public static func textHash(_ text: String, origin: ClipboardHistoryOrigin) -> String {
        contentHash(for: Data(text.utf8), prefix: "text:\(origin.rawValue)")
    }

    public static func imageHash(_ data: Data) -> String {
        contentHash(for: data, prefix: "image")
    }

    public static func fileHash(path: String, isDirectory: Bool) -> String {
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
