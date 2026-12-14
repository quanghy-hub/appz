import SwiftUI

/// Style variants for `AppzSectionHeader`: the uppercase menu-bar heading, or the quieter
/// settings-detail label (see `AppzSettingsSectionLabel`).
public enum AppzSectionHeaderStyle: Sendable {
    case menu
    case settings
}

/// Uppercase secondary section heading shared by compact menu-bar popups.
public struct AppzSectionHeader: View {
    public let title: String
    public let style: AppzSectionHeaderStyle

    public init(title: String, style: AppzSectionHeaderStyle = .menu) {
        self.title = title
        self.style = style
    }

    public var body: some View {
        switch style {
        case .menu:
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
        case .settings:
            Text(title)
                .font(AppzSettingsMetrics.sectionFont)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
        }
    }
}
