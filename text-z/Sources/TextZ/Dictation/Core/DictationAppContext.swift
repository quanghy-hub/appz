import Foundation

/// Ngữ cảnh nhẹ theo app đích: bổ sung từ vựng phù hợp (không ghi đè danh sách user)
/// và không tự ép dấu chấm cuối câu ở các app chat.
public enum DictationAppContext {
    /// Trần từ vựng gửi lên Gemini Live `customVocabulary`.
    public static let maxVocabularyCount = 100

    /// Các app chat ngắn: không tự ép dấu `.` cuối câu khi engine chưa đặt dấu câu.
    private static let chatBundleIDs: Set<String> = [
        "com.meta.endo", // Muse
        "ru.keepcoder.Telegram", // Telegram
        "com.apple.MobileSMS", // Messages
        "com.tinyspeck.slackmacgap", // Slack
        "com.hnc.Discord", // Discord
        "net.whatsapp.WhatsApp", // WhatsApp
        "com.facebook.archon" // Messenger
    ]

    /// Các app code / dev / terminal hay trộn thuật ngữ kỹ thuật.
    private static let codingBundleIDs: Set<String> = [
        "com.google.antigravity",
        "com.apple.dt.Xcode",
        "com.microsoft.VSCode",
        "dev.lmux.app"
    ]

    private static let ecosystemTerms = [
        "TextZ", "Seek", "TapMouse", "Monitor-Z", "AppzKit",
        "Antigravity", "Helium", "Muse", "Gemini", "Groq", "Telegram"
    ]

    private static let codingTerms = [
        "Swift", "SwiftUI", "Xcode", "XcodeGen", "Git", "PR", "API", "JSON", "CLI",
        "localhost", "AXValue", "build", "lint", "test", "commit", "push", "deploy"
    ]

    private static let chatTerms = [
        "OK", "check", "file", "link", "meeting", "deadline"
    ]

    /// Chỉ ép dấu `.` cuối câu ngoài các app chat chuyên dụng.
    public static func shouldAppendTerminalPeriod(bundleID: String?) -> Bool {
        guard let bundleID else { return true }
        return !chatBundleIDs.contains(bundleID)
    }

    /// Gộp từ vựng của user (giữ nguyên thứ tự ưu tiên) với từ vựng ngữ cảnh theo app đích,
    /// khử trùng lặp không phân biệt hoa thường và kẹp tối đa `maxVocabularyCount` từ.
    public static func vocabulary(base: [String], bundleID: String?) -> [String] {
        var extra = ecosystemTerms
        if let bundleID {
            if codingBundleIDs.contains(bundleID) {
                extra.append(contentsOf: codingTerms)
            } else if chatBundleIDs.contains(bundleID) {
                extra.append(contentsOf: chatTerms)
            }
        }
        var seen = Set<String>()
        var result: [String] = []
        result.reserveCapacity(min(maxVocabularyCount, base.count + extra.count))
        for raw in base + extra {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.precomposedStringWithCanonicalMapping.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(trimmed)
            if result.count >= maxVocabularyCount { break }
        }
        return result
    }
}
