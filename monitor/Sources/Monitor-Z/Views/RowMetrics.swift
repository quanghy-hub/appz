import CoreGraphics

/// One source of truth for compact menu-row geometry so controls line up across sections
/// and every interactive element keeps at least a 28pt hit target.
enum RowMetrics {
    /// Height of a single mixer row.
    static let rowHeight: CGFloat = 28
    /// Vertical gap between mixer rows.
    static let rowSpacing: CGFloat = 12
    /// Minimum hit target for icon buttons, color wells and sliders.
    static let hitTarget: CGFloat = 28
    /// Diameter of the circular color well next to the CPU / RAM / battery toggles.
    static let colorWellSize: CGFloat = 18
    /// Square size of an app icon in a mixer row.
    static let appIconSize: CGFloat = 28
    /// Width reserved for the CPU / RAM / battery toggle labels.
    static let toggleLabelWidth: CGFloat = 52
    /// Width reserved for the mixer app name.
    static let mixerTitleWidth: CGFloat = 100
}
