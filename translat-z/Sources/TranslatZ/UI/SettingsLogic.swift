import Foundation

public enum SettingsLogic {
    // MARK: - Clipboard History Limit

    public static let historyLimitRange: ClosedRange<Double> = 10 ... 500
    public static let defaultHistoryLimit: Double = 100
    public static let historyLimitStep: Double = 10

    public static func clampHistoryLimit(_ value: Double) -> Double {
        min(max(value, historyLimitRange.lowerBound), historyLimitRange.upperBound)
    }

    public static func isValidHistoryLimit(_ value: Double) -> Bool {
        historyLimitRange.contains(value)
    }

    public static func parseHistoryLimit(_ string: String) -> Double? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let cleaned = trimmed.replacingOccurrences(of: "items", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let num = Double(cleaned), !num.isNaN, !num.isInfinite else { return nil }
        return clampHistoryLimit(num)
    }

    public static func formatHistoryLimit(_ value: Double) -> String {
        "\(Int(clampHistoryLimit(value))) items"
    }

    // MARK: - Font Size

    public static let fontSizeRange: ClosedRange<Double> = 11 ... 20
    public static let defaultFontSize: Double = 14
    public static let fontSizeStep: Double = 1

    public static func clampFontSize(_ value: Double) -> Double {
        min(max(value, fontSizeRange.lowerBound), fontSizeRange.upperBound)
    }

    public static func isValidFontSize(_ value: Double) -> Bool {
        fontSizeRange.contains(value)
    }

    public static func parseFontSize(_ string: String) -> Double? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let cleaned = trimmed.replacingOccurrences(of: "pt", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let num = Double(cleaned), !num.isNaN, !num.isInfinite else { return nil }
        return clampFontSize(num)
    }

    public static func formatFontSize(_ value: Double) -> String {
        "\(Int(clampFontSize(value))) pt"
    }

    // MARK: - Auto-Hide Seconds

    public static let autoHideSecondsRange: ClosedRange<Double> = 0 ... 30
    public static let defaultAutoHideSeconds: Double = 0

    public static func clampAutoHideSeconds(_ value: Double) -> Double {
        min(max(value, autoHideSecondsRange.lowerBound), autoHideSecondsRange.upperBound)
    }

    public static func isValidAutoHideSeconds(_ value: Double) -> Bool {
        autoHideSecondsRange.contains(value)
    }

    public static func parseAutoHideSeconds(_ string: String) -> Double? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        if trimmed == "off" {
            return 0
        }
        let stripped = trimmed.hasSuffix("s") ? String(trimmed.dropLast()) : trimmed
        let cleaned = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" }), let num = Double(cleaned), !num.isNaN,
              !num.isInfinite else { return nil }
        return clampAutoHideSeconds(num)
    }

    public static func formatAutoHideSeconds(_ value: Double, step: Double = 1) -> String {
        let clamped = clampAutoHideSeconds(value)
        if clamped == 0 {
            return "Off"
        }
        if step < 1 {
            return String(format: "%.1fs", clamped)
        }
        return "\(Int(clamped))s"
    }

    // MARK: - Display Folder Name

    public static func displayFolderName(for path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "Downloads"
        }
        let standardized = (trimmed as NSString).standardizingPath
        let lastComponent = (standardized as NSString).lastPathComponent
        return lastComponent.isEmpty ? standardized : lastComponent
    }
}
