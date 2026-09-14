import Foundation

public enum ClipboardHistoryKind: String, Codable, Sendable {
    case text
    case image
    case file
    case folder
}

public enum ClipboardHistoryOrigin: String, Codable, Sendable {
    case clipboard
    case ocr
}

public struct ClipboardHistoryItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var kind: ClipboardHistoryKind
    public var origin: ClipboardHistoryOrigin?
    public var createdAt: Date
    public var preview: String
    public var isPinned: Bool
    public var text: String?
    public var imageFileName: String?
    public var imageWidth: Double?
    public var imageHeight: Double?
    public var filePath: String?
    public var contentHash: String

    public var isImage: Bool {
        kind == .image
    }

    public var isOCRText: Bool {
        kind == .text && origin == .ocr
    }
}
