import AppKit
import SwiftUI

// MARK: - Design tokens

/// Shared measurements and type scale for the settings window.
///
/// Every settings screen uses these values so the four tabs read as one product instead of
/// four separate screens. Add a token here before hard-coding a number in a view.
public enum AppzSettingsMetrics {
    public static let sidebarMinWidth: CGFloat = 220
    public static let sidebarIdealWidth: CGFloat = 220
    public static let sidebarMaxWidth: CGFloat = 320
    public static let sidebarRowInset = EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8)

    public static let detailPadding: CGFloat = 22
    public static let detailMaxWidth: CGFloat = 680
    public static let sectionSpacing: CGFloat = 18
    public static let rowSpacing: CGFloat = 8
    public static let cardCornerRadius: CGFloat = 8

    public static let titleFont = Font.system(size: 21, weight: .bold)
    public static let subtitleFont = Font.system(size: 12)
    public static let rowTitleFont = Font.system(size: 13, weight: .semibold)
    public static let rowSubtitleFont = Font.system(size: 11)
    public static let sectionFont = Font.system(size: 12, weight: .semibold)
    public static let captionFont = Font.system(size: 11)
    public static let rowLabelWidth: CGFloat = 150
}

// MARK: - Split layout

/// The one split layout for every settings tab: a resizable sidebar on the left and a
/// scrollable, width-capped detail column on the right.
public struct AppzSettingsSplitLayout<Sidebar: View, Detail: View>: View {
    private let sidebar: Sidebar
    private let detail: Detail

    public init(@ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: () -> Detail) {
        self.sidebar = sidebar()
        self.detail = detail()
    }

    public var body: some View {
        HSplitView {
            sidebar
                .layoutPriority(-1)

            ScrollView {
                VStack(alignment: .leading, spacing: AppzSettingsMetrics.sectionSpacing) {
                    detail
                }
                .padding(AppzSettingsMetrics.detailPadding)
                .frame(maxWidth: AppzSettingsMetrics.detailMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }
}

// MARK: - Sidebar

/// Native sidebar list shared by every settings tab.
///
/// `List` keeps macOS selection behavior (highlight, arrow keys, VoiceOver) while the row content
/// stays fully custom.
public struct AppzSettingsSidebarList<Item: Hashable, RowContent: View>: View {
    public let items: [Item]
    @Binding public var selection: Item?
    @ViewBuilder public let rowContent: (Item) -> RowContent

    public init(
        items: [Item],
        selection: Binding<Item?>,
        @ViewBuilder rowContent: @escaping (Item) -> RowContent
    ) {
        self.items = items
        _selection = selection
        self.rowContent = rowContent
    }

    public var body: some View {
        List(selection: $selection) {
            ForEach(items, id: \.self) { item in
                rowContent(item)
                    .tag(item)
                    .listRowInsets(AppzSettingsMetrics.sidebarRowInset)
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(
            minWidth: AppzSettingsMetrics.sidebarMinWidth,
            idealWidth: AppzSettingsMetrics.sidebarIdealWidth,
            maxWidth: AppzSettingsMetrics.sidebarMaxWidth
        )
    }
}

/// Row content for `AppzSettingsSidebarList`: one leading visual, a title, an optional subtitle and
/// an optional count badge. Selection highlight is drawn by the enclosing `List`.
public struct AppzSettingsSidebarRow: View {
    public let title: String
    public var subtitle: String?
    public var icon: String?
    public var leading: AnyView?
    public var badge: Int?

    public init(
        title: String,
        subtitle: String? = nil,
        icon: String? = nil,
        leading: AnyView? = nil,
        badge: Int? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.leading = leading
        self.badge = badge
    }

    public var body: some View {
        HStack(spacing: 10) {
            if let leading {
                leading
                    .frame(width: 40, height: 30)
                    .accessibilityHidden(true)
            } else if let icon {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppzSettingsMetrics.rowTitleFont)
                    .foregroundColor(.primary)
                    .lineLimit(1)

                if let subtitle {
                    Text(subtitle)
                        .font(AppzSettingsMetrics.rowSubtitleFont)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if let badge, badge > 0 {
                Text("\(badge)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                    .accessibilityLabel(Text("\(badge) active"))
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Detail header

/// Title + subtitle used at the top of every detail column. Long explanations collapse into an
/// info popover instead of a paragraph of body text.
public struct AppzSettingsDetailHeader: View {
    public let title: String
    public var subtitle: String?
    public var info: String?

    @State private var showsInfo = false

    public init(title: String, subtitle: String? = nil, info: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.info = info
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(AppzSettingsMetrics.titleFont)
                    .accessibilityAddTraits(.isHeader)

                if let info {
                    Button {
                        showsInfo.toggle()
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    .help("More information")
                    .popover(isPresented: $showsInfo, arrowEdge: .bottom) {
                        Text(info)
                            .font(AppzSettingsMetrics.subtitleFont)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(12)
                            .frame(width: 300, alignment: .leading)
                    }
                    .accessibilityLabel("More information")
                }
            }

            if let subtitle {
                Text(subtitle)
                    .font(AppzSettingsMetrics.subtitleFont)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Section label

/// Small heading above a group of rows inside a detail column.
public struct AppzSettingsSectionLabel: View {
    public let title: String

    public init(title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title)
            .font(AppzSettingsMetrics.sectionFont)
            .foregroundColor(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}
