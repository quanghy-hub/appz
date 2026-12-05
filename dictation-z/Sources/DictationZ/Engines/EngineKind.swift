import Foundation

/// Engine chuyển giọng nói thành chữ. Thứ tự ưu tiên do người dùng đặt trong Settings.
enum EngineKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case gemini
    case groq
    case apple

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .gemini: "Gemini Live"
        case .groq: "Groq Whisper"
        case .apple: "Apple (offline)"
        }
    }

    var detail: String {
        switch self {
        case .gemini: "Chất lượng tốt nhất, hiện chữ khi đang nói, cần mạng"
        case .groq: "Dự phòng, rẻ và nhanh, chờ nói xong mới gửi"
        case .apple: "Không cần mạng, không cần key, không trộn tiếng Anh"
        }
    }

    /// Engine cloud cần API key; Apple Speech thì không.
    var requiresAPIKey: Bool {
        self != .apple
    }
}

struct TranscriptUpdate: Sendable, Equatable {
    var text: String
    var isFinal: Bool
}
