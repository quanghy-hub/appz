import Foundation

public enum SettingsLogic {
    // MARK: - Clipboard History Limit

    public static let historyLimitRange: ClosedRange<Double> = 10 ... 500
    public static let historyLimitStep: Double = 10

    public static func clampHistoryLimit(_ value: Double) -> Double {
        min(max(value, historyLimitRange.lowerBound), historyLimitRange.upperBound)
    }

    // MARK: - Font Size

    public static let fontSizeRange: ClosedRange<Double> = 11 ... 20
    public static let fontSizeStep: Double = 1

    public static func clampFontSize(_ value: Double) -> Double {
        min(max(value, fontSizeRange.lowerBound), fontSizeRange.upperBound)
    }

    // MARK: - Auto-Hide Seconds

    public static let autoHideSecondsRange: ClosedRange<Double> = 0 ... 30

    public static func clampAutoHideSeconds(_ value: Double) -> Double {
        min(max(value, autoHideSecondsRange.lowerBound), autoHideSecondsRange.upperBound)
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
