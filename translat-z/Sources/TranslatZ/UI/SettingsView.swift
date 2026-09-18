import AppKit
import AppzUI
import SwiftUI

struct SettingsView: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject var appSettings: AppSettings
    @State private var selectedTab = 0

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
                        String(localized: "settings.tab.api"),
                        String(localized: "settings.tab.offline"),
                    ],
                    icons: ["character.book.closed.fill", "doc.on.clipboard", "key", "wifi.slash"]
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
                    ClipZSettingsTab(appSettings: appSettings)
                case 2:
                    APISettingsTab(manager: manager)
                case 3:
                    OfflineSettingsTab(manager: manager, store: OfflineTranslationStore.shared)
                default:
                    EmptyView()
                }
            }
            .background(Color(NSColor.windowBackgroundColor))
        }
        .frame(width: UIConstants.Panel.settingsWidth, height: UIConstants.Panel.settingsHeight)
    }
}
