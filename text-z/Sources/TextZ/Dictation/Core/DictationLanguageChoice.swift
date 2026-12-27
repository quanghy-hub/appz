import Foundation

/// Ngôn ngữ dictation user chọn.
///
/// `.auto` (mặc định) giữ nguyên hành vi cũ: Gemini nhận danh sách `languageCodes`
/// rỗng, Groq không gửi tham số `language`, Apple dùng locale ưa thích của hệ thống —
/// mọi engine tự nhận diện, kể cả câu trộn Việt–Anh. Chọn tiếng Việt/Tiếng Anh sẽ ép
/// ngôn ngữ đó cho cả ba engine.
public enum DictationLanguageChoice: String, CaseIterable, Identifiable {
    case auto
    case vietnamese
    case english

    public var id: String {
        rawValue
    }

    /// Mã BCP-47 rút gọn cho Groq/Gemini; `nil` ở `.auto` = engine tự nhận diện.
    public var code: String? {
        switch self {
        case .auto: nil
        case .vietnamese: "vi"
        case .english: "en"
        }
    }

    /// Locale cho Apple Speech; `nil` ở `.auto` = dùng `AppleSpeechEngine.defaultLocale`.
    public var appleLocale: Locale? {
        switch self {
        case .auto: nil
        case .vietnamese: Locale(identifier: "vi_VN")
        case .english: Locale(identifier: "en_US")
        }
    }

    public var displayName: String {
        switch self {
        case .auto:
            L10n.string("dictation.language.auto.displayName")
        case .vietnamese:
            L10n.string("dictation.language.vietnamese.displayName")
        case .english:
            L10n.string("dictation.language.english.displayName")
        }
    }
}
