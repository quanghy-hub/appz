import AppKit
import AppzUI
import SwiftUI

struct SettingsView: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject var appSettings: AppSettings
    @ObservedObject var screenRecordingSettings: ScreenRecordingSettings
    @State private var selectedTab = 0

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
        VStack(spacing: 0) {
            // Tab Selector
            HStack {
                Spacer()
                CustomSegmentedPicker(
                    selection: $selectedTab,
                    items: [
                        String(localized: "settings.tab.translatz"),
                        String(localized: "settings.tab.clipz"),
                        String(localized: "settings.tab.api")
                    ],
                    icons: ["character.book.closed.fill", "doc.on.clipboard", "key"]
                )
                .accessibilityLabel(String(localized: "settings.tab.picker"))
                Spacer()
            }
            .padding(.vertical, 10)
            .background(Color(NSColor.windowBackgroundColor))

            Divider()

            Group {
                switch selectedTab {
                case 0:
                    TranslatZSettingsTab(manager: manager, appSettings: appSettings)
                case 1:
                    ClipZSettingsTab(
                        appSettings: appSettings,
                        screenRecordingSettings: screenRecordingSettings
                    )
                case 2:
                    APISettingsTab(manager: manager)
                default:
                    EmptyView()
                }
            }
            .background(Color(NSColor.windowBackgroundColor))
        }
        .frame(width: UIConstants.Panel.settingsWidth, height: UIConstants.Panel.settingsHeight)
    }
}
