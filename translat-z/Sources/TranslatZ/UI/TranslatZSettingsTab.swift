import AppzUI
import SwiftUI

struct TranslatZSettingsTab: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject var appSettings: AppSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Card 1: General
                AppzSettingsCard(title: "General", icon: "gearshape") {
                    AppzSettingsRow(title: "Launch at Login", subtitle: "Automatically start Translat-Z when logging in") {
                        Toggle("", isOn: Binding(
                            get: { appSettings.launchAtLogin },
                            set: { appSettings.setLaunchAtLogin($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    if let launchAtLoginError = appSettings.launchAtLoginError {
                        AppzSettingsDivider()
                        Text(launchAtLoginError)
                            .font(.system(size: 11))
                            .foregroundColor(.red)
                            .padding(.vertical, 4)
                    }
                }

                // Card 2: Translation Engine
                AppzSettingsCard(title: "Translation Engine", icon: "character.book.closed") {
                    AppzSettingsRow(title: "Active Provider:", subtitle: "Select primary translation backend") {
                        Picker("", selection: $manager.activeEngineName) {
                            ForEach(manager.availableEngines, id: \.self) { engine in
                                Text(engine).tag(engine)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 140)
                    }

                    AppzSettingsDivider()

                    AppzSettingsRow(title: "Auto-detect English/Vietnamese", subtitle: "Automatically swap source and target languages") {
                        Toggle("", isOn: $manager.autoDetectLanguage)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    AppzSettingsDivider()

                    AppzSettingsRow(title: "Default Languages:", subtitle: "Used when auto-detection is off") {
                        languagePickerRow
                    }
                    .disabled(manager.autoDetectLanguage)
                    .opacity(manager.autoDetectLanguage ? 0.55 : 1.0)
                }

                // Card 3: Shortcuts & Timing
                AppzSettingsCard(title: "Shortcuts & Actions", icon: "keyboard") {
                    HotkeyToggleSettingRow(
                        title: "Selection hotkey",
                        subtitle: "Translate highlighted text instantly",
                        icon: "selection.pin.in.out",
                        isOn: $appSettings.enableSelectionTranslateHotkey,
                        text: $appSettings.selectionTranslateShortcutText,
                        shortcut: appSettings.selectionTranslateShortcut
                    )

                    AppzSettingsDivider()

                    HotkeyToggleSettingRow(
                        title: "Hover hotkey",
                        subtitle: "Translate word under cursor",
                        icon: "cursorarrow.rays",
                        isOn: $appSettings.enableHoverTranslateHotkey,
                        text: $appSettings.hoverTranslateShortcutText,
                        shortcut: appSettings.hoverTranslateShortcut
                    )

                    AppzSettingsDivider()

                    SecondsSliderSettingRow(
                        title: "Auto-hide window:",
                        subtitle: "Close popup after inactive seconds",
                        icon: "timer",
                        value: $appSettings.translationPanelAutoHideSeconds,
                        range: 0 ... 30
                    )
                }

                // Card 4: Offline Model
                AppzSettingsCard(title: String(localized: "offline.title"), icon: "wifi.slash") {
                    AppzSettingsRow(title: String(localized: "offline.enable"), subtitle: String(localized: "offline.enable.info")) {
                        Toggle("", isOn: $manager.offlineTranslationEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    AppzSettingsDivider()

                    OfflineInlineStatusView(store: OfflineTranslationStore.shared)
                        .padding(.vertical, 4)
                }

                SettingsInfoRow(text: "Examples: option+d, cmd+shift+t, control+option+s")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }

    private var languagePickerRow: some View {
        HStack(spacing: 8) {
            Picker("", selection: $manager.sourceLanguage) {
                ForEach(Language.allCases, id: \.self) { lang in
                    Text(lang.name).tag(lang)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 90)

            Image(systemName: "arrow.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.secondary)

            Picker("", selection: $manager.targetLanguage) {
                ForEach(Language.allCases, id: \.self) { lang in
                    Text(lang.name).tag(lang)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 90)
        }
    }
}
