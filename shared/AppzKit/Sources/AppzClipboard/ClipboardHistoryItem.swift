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
    public var lastUsedAt: Date?
    public var preview: String
    public var isPinned: Bool
    public var text: String?
    public var imageFileName: String?
    public var imageWidth: Double?
    public var imageHeight: Double?
    public var filePath: String?
    public var contentHash: String
    /// Size of the stored PNG in bytes (nil on older manifests; derived from disk on load).
    public var imageByteSize: Int?
    public var isTruncated: Bool

    public enum CodingKeys: String, CodingKey {
        case id
        case kind
        case origin
        case createdAt
        case lastUsedAt
        case preview
        case isPinned
        case text
        case imageFileName
        case imageWidth
        case imageHeight
        case filePath
        case contentHash
        case imageByteSize
        case isTruncated
    }

    public init(
        id: UUID = UUID(),
        kind: ClipboardHistoryKind,
        origin: ClipboardHistoryOrigin? = nil,
        createdAt: Date = Date(),
        lastUsedAt: Date? = nil,
        preview: String,
        isPinned: Bool = false,
        text: String? = nil,
        imageFileName: String? = nil,
        imageWidth: Double? = nil,
        imageHeight: Double? = nil,
        filePath: String? = nil,
        contentHash: String,
        imageByteSize: Int? = nil,
        isTruncated: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.origin = origin
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
        self.preview = preview
        self.isPinned = isPinned
        self.text = text
        self.imageFileName = imageFileName
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.filePath = filePath
        self.contentHash = contentHash
        self.imageByteSize = imageByteSize
        self.isTruncated = isTruncated
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(ClipboardHistoryKind.self, forKey: .kind)
        origin = try container.decodeIfPresent(ClipboardHistoryOrigin.self, forKey: .origin)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        lastUsedAt = try container.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        preview = try container.decode(String.self, forKey: .preview)
        isPinned = try container.decode(Bool.self, forKey: .isPinned)
        text = try container.decodeIfPresent(String.self, forKey: .text)
        imageFileName = try container.decodeIfPresent(String.self, forKey: .imageFileName)
        imageWidth = try container.decodeIfPresent(Double.self, forKey: .imageWidth)
        imageHeight = try container.decodeIfPresent(Double.self, forKey: .imageHeight)
        filePath = try container.decodeIfPresent(String.self, forKey: .filePath)
        contentHash = try container.decode(String.self, forKey: .contentHash)
        imageByteSize = try container.decodeIfPresent(Int.self, forKey: .imageByteSize)
        isTruncated = try container.decodeIfPresent(Bool.self, forKey: .isTruncated) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(origin, forKey: .origin)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(lastUsedAt, forKey: .lastUsedAt)
        try container.encode(preview, forKey: .preview)
        try container.encode(isPinned, forKey: .isPinned)
        try container.encodeIfPresent(text, forKey: .text)
        try container.encodeIfPresent(imageFileName, forKey: .imageFileName)
        try container.encodeIfPresent(imageWidth, forKey: .imageWidth)
        try container.encodeIfPresent(imageHeight, forKey: .imageHeight)
        try container.encodeIfPresent(filePath, forKey: .filePath)
        try container.encode(contentHash, forKey: .contentHash)
        try container.encodeIfPresent(imageByteSize, forKey: .imageByteSize)
        try container.encode(isTruncated, forKey: .isTruncated)
    }

    public var isOCRText: Bool {
        kind == .text && origin == .ocr
    }
}
