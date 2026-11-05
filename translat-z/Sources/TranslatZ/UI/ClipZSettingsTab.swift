import AppzUI
import SwiftUI

struct ClipZSettingsTab: View {
    @ObservedObject var appSettings: AppSettings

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
                            shortcut: appSettings.clipzShortcut,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "Capture shortcut:",
                            icon: "camera.viewfinder",
                            text: $appSettings.clipzCaptureShortcutText,
                            shortcut: appSettings.clipzCaptureShortcut,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "Window capture:",
                            icon: "macwindow",
                            text: $appSettings.clipzWindowCaptureShortcutText,
                            shortcut: appSettings.clipzWindowCaptureShortcut,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "OCR shortcut:",
                            icon: "text.viewfinder",
                            text: $appSettings.clipzOCRShortcutText,
                            shortcut: appSettings.clipzOCRShortcut,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "AI UI debug:",
                            icon: "ladybug",
                            text: $appSettings.uiDebugCaptureShortcutText,
                            shortcut: appSettings.uiDebugCaptureShortcut,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "AI debug window:",
                            icon: "window.badge.magnifyingglass",
                            text: $appSettings.uiDebugWindowCaptureShortcutText,
                            shortcut: appSettings.uiDebugWindowCaptureShortcut,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: "Google selected:",
                            icon: "magnifyingglass",
                            text: $appSettings.searchSelectionShortcutText,
                            shortcut: appSettings.searchSelectionShortcut,
                            allowsClearing: true
                        )
                    }

                    AppzSettingsDivider()

                    AppzSettingsRow(
                        title: "Bỏ qua nội dung từ trình quản lý mật khẩu",
                        subtitle: "Những mục này không bao giờ được lưu vào lịch sử."
                    ) {
                        Toggle("", isOn: $appSettings.ignoreConcealedClipboardItems)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }

                // Card 2: Screen Recording
                ScreenRecordingSettingsSection(settings: ScreenRecordingSettings.shared)

                // Card 3: Storage & Appearance
                if appSettings.enableClipboardHistory {
                    AppzSettingsCard(title: "Appearance & Storage", icon: "slider.horizontal.3") {
                        NumberSliderSettingRow(
                            title: "History capacity:",
                            icon: "tray.full",
                            value: $appSettings.clipboardHistoryLimit,
                            range: 10 ... 500,
                            step: 10,
                            suffix: "items"
                        )

                        AppzSettingsDivider()

                        NumberSliderSettingRow(
                            title: "Panel font size:",
                            icon: "textformat.size",
                            value: $appSettings.clipzFontSize,
                            range: 11 ... 20,
                            step: 1,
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
