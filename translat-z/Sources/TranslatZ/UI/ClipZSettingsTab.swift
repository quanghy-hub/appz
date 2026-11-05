import AppzUI
import SwiftUI

struct ClipZSettingsTab: View {
    @ObservedObject var appSettings: AppSettings
    @ObservedObject var screenRecordingSettings: ScreenRecordingSettings

    init(
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings = .shared
    ) {
        self.appSettings = appSettings
        self.screenRecordingSettings = screenRecordingSettings
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Card 1: Clipz Core & Shortcuts
                AppzSettingsCard(title: "Clipz History", icon: "doc.on.clipboard") {
                    AppzSettingsRow(
                        title: "Save clipboard history",
                        subtitle: "Capture copied text, images, and snippets in the background"
                    ) {
                        Toggle("", isOn: $appSettings.enableClipboardHistory)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    if appSettings.enableClipboardHistory {
                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "Clipz shortcut:",
                            icon: "keyboard",
                            text: $appSettings.clipzShortcutText,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "Capture shortcut:",
                            icon: "camera.viewfinder",
                            text: $appSettings.clipzCaptureShortcutText,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "Window capture:",
                            icon: "macwindow",
                            text: $appSettings.clipzWindowCaptureShortcutText,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "OCR shortcut:",
                            icon: "text.viewfinder",
                            text: $appSettings.clipzOCRShortcutText,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "AI UI debug:",
                            icon: "ladybug",
                            text: $appSettings.uiDebugCaptureShortcutText,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "AI debug window:",
                            icon: "window.badge.magnifyingglass",
                            text: $appSettings.uiDebugWindowCaptureShortcutText,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "Google selected:",
                            icon: "magnifyingglass",
                            text: $appSettings.searchSelectionShortcutText,
                            allowsClearing: true
                        )
                    }

                    AppzSettingsDivider()

                    AppzSettingsRow(
                        title: String(localized: "ignore-concealed-title", defaultValue: "Bỏ qua nội dung từ trình quản lý mật khẩu"),
                        subtitle: String(localized: "ignore-concealed-subtitle", defaultValue: "Những mục này không bao giờ được lưu vào lịch sử.")
                    ) {
                        Toggle("", isOn: $appSettings.ignoreConcealedClipboardItems)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }

                // Card 2: Screen Recording
                ScreenRecordingSettingsSection(settings: screenRecordingSettings)

                // Card 3: Storage & Appearance
                if appSettings.enableClipboardHistory {
                    AppzSettingsCard(title: "Appearance & Storage", icon: "slider.horizontal.3") {
                        NumberSliderSettingRow(
                            title: "History capacity:",
                            icon: "tray.full",
                            value: Binding(
                                get: { appSettings.clipboardHistoryLimit },
                                set: { appSettings.clipboardHistoryLimit = SettingsLogic.clampHistoryLimit($0) }
                            ),
                            range: SettingsLogic.historyLimitRange,
                            step: SettingsLogic.historyLimitStep,
                            suffix: "items"
                        )

                        AppzSettingsDivider()

                        NumberSliderSettingRow(
                            title: "Panel font size:",
                            icon: "textformat.size",
                            value: Binding(
                                get: { appSettings.clipzFontSize },
                                set: { appSettings.clipzFontSize = SettingsLogic.clampFontSize($0) }
                            ),
                            range: SettingsLogic.fontSizeRange,
                            step: SettingsLogic.fontSizeStep,
                            suffix: "pt"
                        )
                    }
                }

                SettingsInfoRow(text: "Shortcuts accept key combinations like option+c, option+shift+c, option+shift+w")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }
}
