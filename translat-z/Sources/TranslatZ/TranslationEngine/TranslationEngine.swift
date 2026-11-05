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

@MainActor
public protocol TranslationEngine {
    var name: String { get }
    func translate(text: String, from: Language, to: Language) async throws -> TranslationResult
}
