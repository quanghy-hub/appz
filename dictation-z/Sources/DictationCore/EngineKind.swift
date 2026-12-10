import Foundation

/// Engine chuyển giọng nói thành chữ. Thứ tự ưu tiên do người dùng đặt trong Settings.
public enum EngineKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case gemini
    case groq
    case apple

    public var id: String {
        rawValue
    }

    public var displayName: String {
        switch self {
        case .gemini: "Gemini Live"
        case .groq: "Groq Whisper"
        case .apple: "Apple (offline)"
        }
    }

    public var detail: String {
        switch self {
        case .gemini: "Chất lượng tốt nhất, hiện chữ khi đang nói, cần mạng"
        case .groq: "Dự phòng, rẻ và nhanh, chờ nói xong mới gửi"
        case .apple: "Không cần mạng, không cần key, không trộn tiếng Anh"
        }
    }

    /// Engine cloud cần API key; Apple Speech thì không.
    public var requiresAPIKey: Bool {
        self != .apple
    }
}

public struct TranscriptUpdate: Sendable, Equatable {
    public var text: String
    public var isFinal: Bool

    public init(text: String, isFinal: Bool) {
        self.text = text
        self.isFinal = isFinal
    }
}

/// Pure engine-selection decision: drop engines that need a missing API key.
public enum EngineSelection {
    public static func resolvedOrder(_ order: [EngineKind], hasKey: (EngineKind) -> Bool) -> [EngineKind] {
        order.filter { !$0.requiresAPIKey || hasKey($0) }
    }
}
