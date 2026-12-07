import AppKit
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
            // Native segmented picker: keyboard navigable with a real focus ring.
            HStack {
                Spacer()
                Picker(L10n.string("settings.tab.picker"), selection: $selectedTab) {
                    Label(L10n.string("settings.tab.translatz"), systemImage: "character.book.closed.fill").tag(0)
                    Label(L10n.string("settings.tab.clipz"), systemImage: "doc.on.clipboard").tag(1)
                    Label(L10n.string("settings.tab.api"), systemImage: "key").tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel(L10n.string("settings.tab.picker"))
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
