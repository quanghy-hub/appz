import AppKit
import AppzUI
import SwiftUI

/// Settings tabs shown in the sidebar of the shared settings scaffold.
private enum SettingsTab: Int, CaseIterable, Hashable {
    case translatz
    case clipz
    case api

    var title: String {
        switch self {
        case .translatz: L10n.string("settings.tab.translatz")
        case .clipz: L10n.string("settings.tab.clipz")
        case .api: L10n.string("settings.tab.api")
        }
    }

    var icon: String {
        switch self {
        case .translatz: "character.book.closed.fill"
        case .clipz: "doc.on.clipboard"
        case .api: "key"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject var appSettings: AppSettings
    @ObservedObject var screenRecordingSettings: ScreenRecordingSettings
    @State private var selectedTab: SettingsTab = .translatz

    init(
        manager: TranslationManager,
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings = .shared
    ) {
        self.manager = manager
        self.appSettings = appSettings
        self.screenRecordingSettings = screenRecordingSettings
    }

    var body: some View {
        AppzSettingsSplitLayout {
            AppzSettingsSidebarList(items: SettingsTab.allCases, selection: sidebarSelection) { tab in
                AppzSettingsSidebarRow(title: tab.title, icon: tab.icon)
            }
            .accessibilityLabel(L10n.string("settings.tab.picker"))
        } detail: {
            detail
        }
        .frame(
            minWidth: AppzPanelMetrics.standardSettingsMinWidth,
            idealWidth: UIConstants.Panel.settingsWidth,
            maxWidth: .infinity
        )
        // No hard minimum height: `NSWindow.minSize` is a frame size (titlebar included), so
        // demanding it here would clip the top of the detail column at small window sizes.
        .frame(
            minHeight: 0,
            idealHeight: UIConstants.Panel.settingsHeight,
            maxHeight: .infinity
        )
        .background(Color(NSColor.windowBackgroundColor))
    }

    /// Sidebar selection keeps the current tab when a selection change is cleared.
    private var sidebarSelection: Binding<SettingsTab?> {
        Binding(
            get: { selectedTab },
            set: { newValue in
                if let newValue {
                    selectedTab = newValue
                }
            }
        )
    }

    @ViewBuilder
    private var detail: some View {
        switch selectedTab {
        case .translatz:
            TranslatZSettingsTab(manager: manager, appSettings: appSettings)
        case .clipz:
            ClipZSettingsTab(
                appSettings: appSettings,
                screenRecordingSettings: screenRecordingSettings
            )
        case .api:
            APISettingsTab(manager: manager)
        }
    }
}
