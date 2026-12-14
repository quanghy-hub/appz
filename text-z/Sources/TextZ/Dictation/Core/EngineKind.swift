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
        case .gemini: L10n.string("dictation.engine.gemini.detail")
        case .groq: L10n.string("dictation.engine.groq.detail")
        case .apple: L10n.string("dictation.engine.apple.detail")
        }
    }

    /// Engine cloud cần API key; Apple Speech thì không.
    public var requiresAPIKey: Bool {
        self != .apple
    }
}

/// Pure engine-selection decision: drop engines that need a missing API key.
public enum EngineSelection {
    public static func resolvedOrder(_ order: [EngineKind], hasKey: (EngineKind) -> Bool) -> [EngineKind] {
        // Lọc engine thiếu key và khử trùng lặp, giữ lần xuất hiện đầu tiên của mỗi engine.
        var seen: Set<EngineKind> = []
        return order.filter { kind in
            guard !seen.contains(kind), !kind.requiresAPIKey || hasKey(kind) else { return false }
            seen.insert(kind)
            return true
        }
    }
}
