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
        let cleaned = trimmed.strippingLocalizedUnit(L10n.string("settings.unit.items"))
        guard let num = Double(cleaned), !num.isNaN, !num.isInfinite else { return nil }
        return clampHistoryLimit(num)
    }

    public static func formatHistoryLimit(_ value: Double) -> String {
        L10n.format("settings.value.items %lld", Int(clampHistoryLimit(value)))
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
        let cleaned = trimmed.strippingLocalizedUnit(L10n.string("settings.unit.points"))
        guard let num = Double(cleaned), !num.isNaN, !num.isInfinite else { return nil }
        return clampFontSize(num)
    }

    public static func formatFontSize(_ value: Double) -> String {
        L10n.format("settings.value.points %lld", Int(clampFontSize(value)))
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
        if trimmed == L10n.string("settings.value.autoHide.off").lowercased() {
            return 0
        }
        let secondsUnit = L10n.string("settings.unit.seconds").lowercased()
        let stripped = trimmed.hasSuffix(secondsUnit) ? String(trimmed.dropLast(secondsUnit.count)) : trimmed
        let cleaned = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" }), let num = Double(cleaned), !num.isNaN,
              !num.isInfinite else { return nil }
        return clampAutoHideSeconds(num)
    }

    public static func formatAutoHideSeconds(_ value: Double, step: Double = 1) -> String {
        let clamped = clampAutoHideSeconds(value)
        if clamped == 0 {
            return L10n.string("settings.value.autoHide.off")
        }
        if step < 1 {
            return L10n.format("settings.value.autoHide.decimalSeconds %@", String(format: "%.1f", clamped))
        }
        return L10n.format("settings.value.autoHide.seconds %lld", Int(clamped))
    }

    // MARK: - Display Folder Name

    public static func displayFolderName(for path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return L10n.string("settings.folder.downloads")
        }
        let standardized = (trimmed as NSString).standardizingPath
        let lastComponent = (standardized as NSString).lastPathComponent
        return lastComponent.isEmpty ? standardized : lastComponent
    }
}

private extension String {
    /// Drops a localized unit suffix ("items", "pt", …) so measure fields keep round-tripping.
    func strippingLocalizedUnit(_ unit: String) -> String {
        replacingOccurrences(of: unit, with: "", options: [.caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
