import CoreGraphics

/// One source of truth for compact menu-row geometry so controls line up across sections
/// and every interactive element keeps at least a 28pt hit target.
public enum AppzRowMetrics {
    /// Height of a single mixer row.
    public static let rowHeight: CGFloat = 28
    /// Vertical gap between mixer rows.
    public static let rowSpacing: CGFloat = 12
    /// Minimum hit target for icon buttons, color wells and sliders.
    public static let hitTarget: CGFloat = 28
    /// Diameter of the circular color well next to unit toggles.
    public static let colorWellSize: CGFloat = 18
    /// Square size of an app icon in a mixer row.
    public static let appIconSize: CGFloat = 28
    /// Width reserved for short toggle labels next to a color well.
    public static let toggleLabelWidth: CGFloat = 52
    /// Width reserved for the mixer app name.
    public static let mixerTitleWidth: CGFloat = 100
}

public extension AppzPanelMetrics {
    /// Width of a compact single-field dialog or sheet (for example a text-field editor).
    static var compactDialogWidth: CGFloat {
        shortcutRecorderWidth
    }

    /// Content padding for a compact sheet/dialog.
    static var sheetContentPadding: CGFloat {
        20
    }
}
