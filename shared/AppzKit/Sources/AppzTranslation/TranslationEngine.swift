import Foundation

public enum Language: String, CaseIterable, Codable, Sendable {
    case english = "en"
    case vietnamese = "vi"
    case chinese = "zh-CHS"

    public var name: String {
        switch self {
        case .english: "English"
        case .vietnamese: "Vietnamese"
        case .chinese: "Chinese"
        }
    }

    public var googleCode: String {
        switch self {
        case .english: "en"
        case .vietnamese: "vi"
        case .chinese: "zh-CN"
        }
    }

    public var youdaoCode: String {
        switch self {
        case .english: "en"
        case .vietnamese: "vi"
        case .chinese: "zh-CHS"
        }
    }

    public var myMemoryCode: String {
        switch self {
        case .english: "en"
        case .vietnamese: "vi"
        case .chinese: "zh-CN"
        }
    }
}

public struct TranslationResult: Codable, Identifiable, Sendable {
    public var id: UUID
    public let text: String
    public let sourceText: String
    public let sourceLanguage: Language
    public let targetLanguage: Language
    public let engineName: String
    public var fallbackNotice: String?

    public init(
        id: UUID = .init(),
        text: String,
        sourceText: String,
        sourceLanguage: Language,
        targetLanguage: Language,
        engineName: String,
        fallbackNotice: String? = nil
    ) {
        self.id = id
        self.text = text
        self.sourceText = sourceText
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.engineName = engineName
        self.fallbackNotice = fallbackNotice
    }
}

/// Stable identity of a translation provider, independent of its display name.
public enum TranslationEngineIdentifier: String, CaseIterable, Codable, Sendable {
    case google
    case myMemory
    case youdao
    case offline
    case custom

    public var displayName: String {
        switch self {
        case .google: "Google Translate"
        case .myMemory: "MyMemory Translate"
        case .youdao: "Youdao Translate"
        case .offline: "Offline phrasebook"
        case .custom: "Custom engine"
        }
    }

    /// Maps a persisted legacy display name to its stable identifier, for one-time
    /// migration of the stored `activeEngineName`. Both offline spellings map to `.offline`.
    public init?(legacyDisplayName name: String) {
        switch name {
        case "Google Translate", "Google": self = .google
        case "MyMemory Translate", "MyMemory": self = .myMemory
        case "Youdao Translate", "Youdao": self = .youdao
        case "Offline (en→vi)", "Offline phrasebook": self = .offline
        default: return nil
        }
    }
}

@MainActor
public protocol TranslationEngine {
    var name: String { get }

    /// Provider identity used for capability checks and ordered fallback.
    var identifier: TranslationEngineIdentifier { get }

    /// Stable domain reported with mapped failures, e.g. `"GoogleTranslator"`.
    var failureDomain: String { get }

    /// `true` when this engine never talks to the network.
    var isOffline: Bool { get }

    /// `true` when the engine handles the requested pair without falling back internally.
    func supports(from: Language, to: Language) -> Bool

    func translate(text: String, from: Language, to: Language) async throws -> TranslationResult
}

public extension TranslationEngine {
    var identifier: TranslationEngineIdentifier {
        .custom
    }

    var failureDomain: String {
        name.isEmpty ? "TranslationEngine" : name.filter { !$0.isWhitespace }
    }

    var isOffline: Bool {
        identifier == .offline
    }

    func supports(from: Language, to: Language) -> Bool {
        from != to
    }
}
