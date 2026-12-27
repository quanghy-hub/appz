import Foundation

/// Fine-grained subtype for plain-text clipboard items, used by the
/// URL / Code / Hex panel filters. Pure classification over the item text:
/// a single-token URL or hex color wins first, code is a conservative
/// heuristic so ordinary prose rarely matches.
enum ClipboardTextSubtype: Equatable, Sendable {
    case url
    case hexColor
    case code

    static func subtype(of text: String) -> ClipboardTextSubtype? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if isURL(trimmed) { return .url }
        if isHexColor(trimmed) { return .hexColor }
        if looksLikeCode(trimmed) { return .code }
        return nil
    }

    private static func isURL(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace) else { return false }
        if text.hasPrefix("http://") || text.hasPrefix("https://") {
            let host = text.drop(while: { $0 != ":" }).dropFirst().dropFirst(2)
            return host.contains(".")
        }
        if text.hasPrefix("www.") {
            return text.dropFirst(4).contains(".")
        }
        return false
    }

    private static func isHexColor(_ text: String) -> Bool {
        let digits: Substring
        if text.hasPrefix("#") {
            digits = text.dropFirst()
        } else if text.hasPrefix("0x") || text.hasPrefix("0X") {
            digits = text.dropFirst(2)
        } else {
            return false
        }
        guard [3, 6, 8].contains(digits.count) else { return false }
        return digits.allSatisfy(\.isHexDigit)
    }

    private static func looksLikeCode(_ text: String) -> Bool {
        let strong = ["{", "}", "=>", "#include", "@interface", "@implementation"]
        let medium = ["()", ";\n", "func ", "import ", "return ", "class ", "struct ", "var ", "let ", ":="]
        let strongHits = strong.filter { text.contains($0) }.count
        let mediumHits = medium.filter { text.contains($0) }.count
        if strongHits >= 2 { return true }
        if strongHits >= 1, mediumHits >= 1 { return true }
        return mediumHits >= 3
    }
}
