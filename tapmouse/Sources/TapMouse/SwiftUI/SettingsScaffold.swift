import SwiftUI
import TapMouseCore

// MARK: - Design tokens

/// Shared measurements and type scale for the settings window.
///
/// Every settings screen uses these values so the four tabs read as one product instead of
/// four separate screens. Add a token here before hard-coding a number in a view.
enum SettingsMetrics {
    static let sidebarMinWidth: CGFloat = 180
    static let sidebarIdealWidth: CGFloat = 220
    static let sidebarMaxWidth: CGFloat = 320
    static let sidebarRowInset = EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8)

    static let detailPadding: CGFloat = 22
    static let detailMaxWidth: CGFloat = 680
    static let sectionSpacing: CGFloat = 18
    static let rowSpacing: CGFloat = 8
    static let cardCornerRadius: CGFloat = 8

    static let titleFont = Font.system(size: 21, weight: .bold)
    static let subtitleFont = Font.system(size: 12)
    static let rowTitleFont = Font.system(size: 13, weight: .semibold)
    static let rowSubtitleFont = Font.system(size: 11)
    static let sectionFont = Font.system(size: 12, weight: .semibold)
    static let captionFont = Font.system(size: 11)
    static let rowLabelWidth: CGFloat = 150
}

// MARK: - Split layout

/// The one split layout for every settings tab: a resizable sidebar on the left and a
/// scrollable, width-capped detail column on the right.
struct SettingsSplitLayout<Sidebar: View, Detail: View>: View {
    private let sidebar: Sidebar
    private let detail: Detail

    init(@ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: () -> Detail) {
        self.sidebar = sidebar()
        self.detail = detail()
    }

    var body: some View {
        HSplitView {
            sidebar

            ScrollView {
                VStack(alignment: .leading, spacing: SettingsMetrics.sectionSpacing) {
                    detail
                }
                .padding(SettingsMetrics.detailPadding)
                .frame(maxWidth: SettingsMetrics.detailMaxWidth, alignment: .leading)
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
struct SettingsSidebarList<Item: Hashable, RowContent: View>: View {
    let items: [Item]
    @Binding var selection: Item?
    @ViewBuilder let rowContent: (Item) -> RowContent

    var body: some View {
        List(selection: $selection) {
            ForEach(items, id: \.self) { item in
                rowContent(item)
                    .tag(item)
                    .listRowInsets(SettingsMetrics.sidebarRowInset)
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(
            minWidth: SettingsMetrics.sidebarMinWidth,
            idealWidth: SettingsMetrics.sidebarIdealWidth,
            maxWidth: SettingsMetrics.sidebarMaxWidth
        )
    }
}

/// Row content for `SettingsSidebarList`: one leading visual, a title, an optional subtitle and
/// an optional count badge. Selection highlight is drawn by the enclosing `List`.
struct SettingsSidebarRow: View {
    let title: String
    var subtitle: String?
    var icon: String?
    var miniTrackpad: TrackpadGestureKind?
    var badge: Int?

    var body: some View {
        HStack(spacing: 10) {
            if let miniTrackpad {
                MiniTrackpadView(position: miniTrackpad)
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
                    .font(SettingsMetrics.rowTitleFont)
                    .foregroundColor(.primary)
                    .lineLimit(1)

                if let subtitle {
                    Text(subtitle)
                        .font(SettingsMetrics.rowSubtitleFont)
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
struct SettingsDetailHeader: View {
    let title: String
    var subtitle: String?
    var info: String?

    @State private var showsInfo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(SettingsMetrics.titleFont)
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
                            .font(SettingsMetrics.subtitleFont)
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
                    .font(SettingsMetrics.subtitleFont)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Section label

/// Small heading above a group of rows inside a detail column.
struct SettingsSectionLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(SettingsMetrics.sectionFont)
            .foregroundColor(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}
