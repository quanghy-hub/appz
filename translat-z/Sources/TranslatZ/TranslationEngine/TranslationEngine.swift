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
    public var id: UUID = .init()
    public let text: String
    public let sourceText: String
    public let sourceLanguage: Language
    public let targetLanguage: Language
    public let engineName: String
}

@MainActor
public protocol TranslationEngine {
    var name: String { get }
    func translate(text: String, from: Language, to: Language) async throws -> TranslationResult
}
