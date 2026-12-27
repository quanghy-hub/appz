import Foundation

/// Làm sạch transcript trước khi chèn. Thuần logic, không phụ thuộc AppKit.
public enum TranscriptPolisher {
    /// Từ đệm một tiếng bỏ được mà không đổi nghĩa. Giữ "ừ", "à", "ạ", "nhé" cuối câu vì chúng có nghĩa.
    private static let fillers: Set<String> = ["ờ", "ơ", "ừm", "hm", "hmm", "um", "uh"]

    /// Cụm đệm nhiều tiếng: phải so theo cụm, token hoá rồi so từng từ thì không bao giờ khớp.
    private static let fillerPhrases: [String] = ["à ừ", "ờ thì"]

    public static func clean(
        _ raw: String,
        vocabulary: [String] = [],
        replacements: [String: String] = [:],
        appendTerminalPeriod: Bool = true
    ) -> String {
        var text = normalize(raw)
        guard !text.isEmpty else { return "" }

        // Thay thế của user phải chạy trước khi bỏ từ đệm: mapping có thể chứa từ đệm ("ờ" → "uhm").
        text = applyReplacements(replacements, to: text)
        // Giá trị thay thế có thể ở dạng NFD; chuẩn hoá lại trước khi xử lý tiếp.
        text = normalize(text)
        guard !text.isEmpty else { return "" }

        text = removeFillers(in: text)
        // Transcript chỉ còn từ đệm: trả rỗng để controller bỏ qua việc chèn.
        guard !text.isEmpty else { return "" }

        text = applyVocabularyCase(vocabulary, to: text)
        text = capitalizeFirstLetter(in: text, vocabulary: vocabulary, replacements: replacements)
        if appendTerminalPeriod {
            text = ensureTerminalPunctuation(in: text)
        }
        return text
    }

    /// Chuẩn hoá Unicode, NBSP và khoảng trắng thừa.
    private static func normalize(_ raw: String) -> String {
        var text = raw.precomposedStringWithCanonicalMapping
        text = text.replacingOccurrences(of: "\u{00A0}", with: " ")
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func removeFillers(in text: String) -> String {
        var result = text.precomposedStringWithCanonicalMapping
        // Cụm dài bỏ trước để "à ừ" không bị xử lý như hai từ rời.
        for phrase in fillerPhrases.sorted(by: { $0.count > $1.count }) {
            let pattern = "(?<![\\p{L}\\p{N}])\(NSRegularExpression.escapedPattern(for: phrase))(?![\\p{L}\\p{N}])"
            result = result.replacingOccurrences(
                of: pattern,
                with: " ",
                options: [.regularExpression, .caseInsensitive]
            )
        }

        let tokens = result.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var kept: [String] = []
        kept.reserveCapacity(tokens.count)
        for (index, token) in tokens.enumerated() {
            let bare = token.trimmingCharacters(in: .punctuationCharacters).lowercased()
            // Chỉ bỏ ở đầu câu hoặc giữa câu; "ừ" cuối câu là câu trả lời, phải giữ.
            let isLast = index == tokens.count - 1
            if !isLast, fillers.contains(bare) {
                continue
            }
            kept.append(token)
        }
        return kept.joined(separator: " ")
    }

    public static func applyReplacements(_ replacements: [String: String], to text: String) -> String {
        guard !replacements.isEmpty else { return text }
        var result = text.precomposedStringWithCanonicalMapping
        // Key do user nhập có thể ở dạng NFD; chuẩn hoá cả key lẫn value về NFC trước khi so khớp.
        var normalized: [String: String] = [:]
        for (heard, written) in replacements {
            normalized[heard.precomposedStringWithCanonicalMapping] = written.precomposedStringWithCanonicalMapping
        }
        // Cụm dài thay trước để "côm mít" không bị "côm" cắt ngang.
        for heard in normalized.keys.sorted(by: { $0.count > $1.count }) {
            guard let written = normalized[heard], !heard.isEmpty else { continue }
            let pattern = "(?<![\\p{L}\\p{N}])\(NSRegularExpression.escapedPattern(for: heard))(?![\\p{L}\\p{N}])"
            result = result.replacingOccurrences(
                of: pattern,
                with: NSRegularExpression.escapedTemplate(for: written),
                options: [.regularExpression, .caseInsensitive]
            )
        }
        return result
    }

    /// Engine hay viết hoa từ tiếng Anh kiểu "Commit"; trả về đúng chữ user đã khai báo.
    public static func applyVocabularyCase(_ vocabulary: [String], to text: String) -> String {
        guard !vocabulary.isEmpty else { return text }
        var result = text
        for rawTerm in vocabulary {
            let term = rawTerm.precomposedStringWithCanonicalMapping
            guard !term.isEmpty else { continue }
            let pattern = "(?<![\\p{L}\\p{N}])\(NSRegularExpression.escapedPattern(for: term))(?![\\p{L}\\p{N}])"
            result = result.replacingOccurrences(
                of: pattern,
                with: NSRegularExpression.escapedTemplate(for: term),
                options: [.regularExpression, .caseInsensitive]
            )
        }
        return result
    }

    /// Viết hoa chữ đầu — trừ khi token đầu là thuật ngữ đã khai báo ("iOS" → không thành "IOS")
    /// hoặc token đầu vốn không phải chữ thường.
    public static func capitalizeFirstLetter(
        in text: String,
        vocabulary: [String] = [],
        replacements: [String: String] = [:]
    ) -> String {
        guard let first = text.first, first.isLetter, first.isLowercase else { return text }
        let token = firstToken(of: text)
        let isProtectedToken = isProtected(token, vocabulary: vocabulary, replacements: replacements)
        guard !containsUppercase(in: token), !isProtectedToken else { return text }
        return first.uppercased() + text.dropFirst()
    }

    public static func ensureTerminalPunctuation(in text: String) -> String {
        guard let last = text.last else { return text }
        // Dấu phẩy/chấm phẩy không kết thúc câu; dấu đóng ngoặc/kép cũng không cần thêm chấm.
        if ".!?:…".contains(last) || closingCharacters.contains(last) {
            return text
        }
        // Chỉ thêm chấm cho văn bản giống câu: URL, tên miền/tập tin và mảnh mã không cần dấu chấm cuối.
        guard !looksNonSentence(text) else { return text }
        return text + "."
    }

    /// URL, domain/tên file một token và dấu hiệu code (backtick, mũi tên, cặp ngoặc rỗng)
    /// không phải câu văn nên không gắn dấu chấm cuối.
    private static func looksNonSentence(_ text: String) -> Bool {
        if text.contains("://") || text.contains("`") || text.contains("=>")
            || text.contains("()") || text.contains("{}")
        {
            return true
        }
        // Một token duy nhất chứa "/" là URL/path; chứa "." với đuôi chữ 2–5 ký tự là domain/tên file.
        guard !text.contains(" ") else { return false }
        if text.contains("/") {
            return true
        }
        guard text.contains(".") else { return false }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard let lastPart = parts.last, (2 ... 5).contains(lastPart.count),
              parts.dropLast().contains(where: { $0.contains(where: \.isLetter) })
        else {
            return false
        }
        return lastPart.allSatisfy(\.isLetter)
    }

    private static let closingCharacters: Set<Character> = [")", "]", "}", "\"", "'", "”", "’", "»"]

    private static func containsUppercase(in token: String) -> Bool {
        token.contains { $0.isUppercase }
    }

    /// Từ đầu tiên của câu, bỏ dấu câu hai đầu.
    private static func firstToken(of text: String) -> String {
        let head = text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).first
        guard let head else { return "" }
        return String(head).trimmingCharacters(in: .punctuationCharacters)
    }

    /// Token đầu đã có chữ hoa/mixed-case theo khai báo của user nên phải giữ nguyên.
    private static func isProtected(
        _ token: String,
        vocabulary: [String],
        replacements: [String: String]
    ) -> Bool {
        let needle = token.lowercased()
        guard !needle.isEmpty else { return false }
        if vocabulary.contains(where: { $0.lowercased() == needle }) {
            return true
        }
        return replacements.contains { heard, written in
            heard.lowercased() == needle || firstToken(of: written).lowercased() == needle
        }
    }
}
