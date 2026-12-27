import AppzUI
import SwiftUI

struct ClipZSettingsTab: View {
    @ObservedObject var appSettings: AppSettings
    @ObservedObject var screenRecordingSettings: ScreenRecordingSettings
    @State private var pillBlockedText = ""
    @State private var pillBlockedDidLoad = false
    @State private var pillBlockedNotice: SettingsNotice?

    init(
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings = .shared
    ) {
        self.appSettings = appSettings
        self.screenRecordingSettings = screenRecordingSettings
    }

    private func savePillBlockedBundleIDs() {
        let ids = pillBlockedText
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        appSettings.textFieldPillBlockedBundleIDs = ids
        pillBlockedNotice = SettingsNotice(L10n.format("settings.clipz.textFieldPillBlocked.savedFormat", ids.count))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppzSettingsMetrics.sectionSpacing) {
            // Card 1: Clipz Core & Shortcuts
            AppzSettingsCard(title: L10n.string("settings.clipz.history.title"), icon: "doc.on.clipboard") {
                AppzSettingsRow(
                    title: L10n.string("settings.clipz.enable.title"),
                    subtitle: L10n.string("settings.clipz.enable.subtitle")
                ) {
                    Toggle("", isOn: $appSettings.enableClipboardHistory)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(L10n.string("settings.clipz.enable.title"))
                }

                if appSettings.enableClipboardHistory {
                    AppzSettingsDivider()

                    ShortcutSettingRow(
                        title: L10n.string("settings.clipz.clipzShortcut.title"),
                        icon: "keyboard",
                        text: $appSettings.clipzShortcutText,
                        allowsClearing: true
                    )

                    AppzSettingsDivider()

                    ShortcutSettingRow(
                        title: L10n.string("settings.clipz.captureShortcut.title"),
                        icon: "camera.viewfinder",
                        text: $appSettings.clipzCaptureShortcutText,
                        allowsClearing: true
                    )

                    AppzSettingsDivider()

                    ShortcutSettingRow(
                        title: L10n.string("settings.clipz.windowCaptureShortcut.title"),
                        icon: "macwindow",
                        text: $appSettings.clipzWindowCaptureShortcutText,
                        allowsClearing: true
                    )

                    AppzSettingsDivider()

                    ShortcutSettingRow(
                        title: L10n.string("settings.clipz.ocrShortcut.title"),
                        icon: "text.viewfinder",
                        text: $appSettings.clipzOCRShortcutText,
                        allowsClearing: true
                    )

                    #if DEBUG
                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: L10n.string("settings.clipz.uiDebugShortcut.title"),
                            icon: "ladybug",
                            text: $appSettings.uiDebugCaptureShortcutText,
                            allowsClearing: true
                        )

                        AppzSettingsDivider()

                        ShortcutSettingRow(
                            title: L10n.string("settings.clipz.uiDebugWindowShortcut.title"),
                            icon: "window.badge.magnifyingglass",
                            text: $appSettings.uiDebugWindowCaptureShortcutText,
                            allowsClearing: true
                        )
                    #endif
                }

                AppzSettingsDivider()

                ShortcutSettingRow(
                    title: L10n.string("settings.clipz.googleSelectedShortcut.title"),
                    icon: "magnifyingglass",
                    text: $appSettings.searchSelectionShortcutText,
                    allowsClearing: true
                )

                AppzSettingsDivider()

                AppzSettingsRow(
                    title: L10n.string("settings.clipz.textFieldPill.title"),
                    subtitle: L10n.string("settings.clipz.textFieldPill.subtitle")
                ) {
                    Toggle("", isOn: $appSettings.enableTextFieldPill)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(L10n.string("settings.clipz.textFieldPill.title"))
                }

                AppzSettingsDivider()

                AppzSettingsRow(
                    title: L10n.string("settings.clipz.ignoreConcealed.title"),
                    subtitle: L10n.string("settings.clipz.ignoreConcealed.subtitle")
                ) {
                    Toggle("", isOn: $appSettings.ignoreConcealedClipboardItems)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(L10n.string("settings.clipz.ignoreConcealed.title"))
                }
            }

            // Card 1b: Text-field pill blocked apps
            AppzSettingsCard(title: L10n.string("settings.clipz.textFieldPillBlocked.title"), icon: "eye.slash") {
                VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                    Text(L10n.string("settings.clipz.textFieldPillBlocked.subtitle"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $pillBlockedText)
                        .font(.system(.callout, design: .monospaced))
                        .frame(height: DictationMetrics.vocabularyEditorHeight)
                        .overlay(
                            RoundedRectangle(cornerRadius: DictationMetrics.vocabularyBorderCornerRadius)
                                .strokeBorder(.quaternary)
                        )
                        .accessibilityLabel(L10n.string("settings.clipz.textFieldPillBlocked.editorAccessibilityLabel"))
                        .onAppear {
                            guard !pillBlockedDidLoad else { return }
                            pillBlockedText = appSettings.textFieldPillBlockedBundleIDs.joined(separator: "\n")
                            pillBlockedDidLoad = true
                        }
                    HStack {
                        SettingsNoticeArea(notice: $pillBlockedNotice)
                        Spacer()
                        Button(L10n.string("settings.clipz.textFieldPillBlocked.saveButton")) { savePillBlockedBundleIDs() }
                            .controlSize(.small)
                            .accessibilityLabel(L10n.string("settings.clipz.textFieldPillBlocked.saveAccessibilityLabel"))
                    }
                }
            }

            // Card 2: Screen Recording
            ScreenRecordingSettingsSection(settings: screenRecordingSettings)

            // Card 3: Storage & Appearance
            if appSettings.enableClipboardHistory {
                AppzSettingsCard(title: L10n.string("settings.clipz.appearance.title"), icon: "slider.horizontal.3") {
                    NumberSliderSettingRow(
                        title: L10n.string("settings.clipz.historyCapacity.title"),
                        icon: "tray.full",
                        value: Binding(
                            get: { appSettings.clipboardHistoryLimit },
                            set: { appSettings.clipboardHistoryLimit = SettingsLogic.clampHistoryLimit($0) }
                        ),
                        range: SettingsLogic.historyLimitRange,
                        step: SettingsLogic.historyLimitStep,
                        suffix: L10n.string("settings.unit.items")
                    )

                    AppzSettingsDivider()

                    NumberSliderSettingRow(
                        title: L10n.string("settings.clipz.fontSize.title"),
                        icon: "textformat.size",
                        value: Binding(
                            get: { appSettings.clipzFontSize },
                            set: { appSettings.clipzFontSize = SettingsLogic.clampFontSize($0) }
                        ),
                        range: SettingsLogic.fontSizeRange,
                        step: SettingsLogic.fontSizeStep,
                        suffix: L10n.string("settings.unit.points")
                    )
                }
            }

            SettingsInfoRow(text: L10n.string("settings.clipz.shortcutHelp"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
