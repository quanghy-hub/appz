import Foundation

/// Luật sửa phiên âm dạng văn bản thuần để user sửa trực tiếp trong Settings.
/// Toàn cục: mỗi dòng `heard -> written`.
/// Theo app: `bundle.id | heard -> written` (bundle id thắng luật toàn cục).
public enum ReplacementRules {
    /// Trần câu gần nhất giữ trong ring-buffer (đầu mảng = mới nhất).
    public static let maxRecentTranscripts = 20

    public static func parseGlobal(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.components(separatedBy: .newlines) {
            guard let rule = parseArrowLine(line) else { continue }
            result[rule.heard] = rule.written
        }
        return result
    }

    public static func serializeGlobal(_ rules: [String: String]) -> String {
        rules.keys.sorted().map { "\($0) -> \(rules[$0] ?? "")" }.joined(separator: "\n")
    }

    public static func parsePerApp(_ text: String) -> [String: [String: String]] {
        var result: [String: [String: String]] = [:]
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let separator = trimmed.firstIndex(of: "|") else { continue }
            let bundleID = trimmed[..<separator].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !bundleID.isEmpty,
                  let rule = parseArrowLine(String(trimmed[trimmed.index(after: separator)...]))
            else { continue }
            result[bundleID, default: [:]][rule.heard] = rule.written
        }
        return result
    }

    public static func serializePerApp(_ rules: [String: [String: String]]) -> String {
        rules.keys.sorted().flatMap { bundleID -> [String] in
            (rules[bundleID] ?? [:]).keys.sorted().map { heard in
                "\(bundleID) | \(heard) -> \(rules[bundleID]?[heard] ?? "")"
            }
        }.joined(separator: "\n")
    }

    /// Gộp luật toàn cục với luật riêng của app đích; luật theo app thắng khi trùng khoá.
    public static func merged(
        base: [String: String],
        appReplacements: [String: [String: String]],
        bundleID: String?
    ) -> [String: String] {
        guard let bundleID, let perApp = appReplacements[bundleID] else { return base }
        return base.merging(perApp) { _, appValue in appValue }
    }

    private static func parseArrowLine(_ line: String) -> (heard: String, written: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let arrow = trimmed.range(of: "->") else { return nil }
        let heard = trimmed[..<arrow.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let written = trimmed[arrow.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty else { return nil }
        return (heard, written)
    }
}
