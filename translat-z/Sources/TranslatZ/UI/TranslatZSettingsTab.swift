import AppzHub
import AppzTranslation
import AppzUI
import SwiftUI

struct TranslatZSettingsTab: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject var appSettings: AppSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Card 1: General
                AppzSettingsCard(title: L10n.string("settings.translatz.general.title"), icon: "gearshape") {
                    AppzSettingsRow(
                        title: L10n.string("settings.launchAtLogin.title"),
                        subtitle: L10n.string("settings.launchAtLogin.subtitle")
                    ) {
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
                AppzSettingsCard(title: L10n.string("settings.engine.title"), icon: "character.book.closed") {
                    AppzSettingsRow(
                        title: L10n.string("settings.engine.provider.title"),
                        subtitle: L10n.string("settings.engine.provider.subtitle")
                    ) {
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

                    AppzSettingsRow(
                        title: L10n.string("settings.engine.autoDetect.title"),
                        subtitle: L10n.string("settings.engine.autoDetect.subtitle")
                    ) {
                        Toggle("", isOn: $manager.autoDetectLanguage)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }

                    AppzSettingsDivider()

                    AppzSettingsRow(
                        title: L10n.string("settings.engine.defaultLanguages.title"),
                        subtitle: L10n.string("settings.engine.defaultLanguages.subtitle")
                    ) {
                        languagePickerRow
                    }
                    .disabled(manager.autoDetectLanguage)
                    .opacity(manager.autoDetectLanguage ? 0.55 : 1.0)

                    AppzSettingsDivider()

                    AppzSettingsRow(
                        title: L10n.string("settings.engine.offline.title"),
                        subtitle: L10n.string("settings.engine.offline.subtitle")
                    ) {
                        Toggle("", isOn: $manager.offlineTranslationEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }

                // Card 3: Shortcuts & Timing
                AppzSettingsCard(title: L10n.string("settings.shortcuts.title"), icon: "keyboard") {
                    HotkeyToggleSettingRow(
                        title: L10n.string("settings.shortcuts.selection.title"),
                        subtitle: L10n.string("settings.shortcuts.selection.subtitle"),
                        icon: "selection.pin.in.out",
                        isOn: $appSettings.enableSelectionTranslateHotkey,
                        text: $appSettings.selectionTranslateShortcutText
                    )

                    AppzSettingsDivider()

                    HotkeyToggleSettingRow(
                        title: L10n.string("settings.shortcuts.hover.title"),
                        subtitle: L10n.string("settings.shortcuts.hover.subtitle"),
                        icon: "cursorarrow.rays",
                        isOn: $appSettings.enableHoverTranslateHotkey,
                        text: $appSettings.hoverTranslateShortcutText
                    )

                    AppzSettingsDivider()

                    SecondsSliderSettingRow(
                        title: L10n.string("settings.shortcuts.autoHide.title"),
                        subtitle: L10n.string("settings.shortcuts.autoHide.subtitle"),
                        icon: "timer",
                        value: Binding(
                            get: { appSettings.translationPanelAutoHideSeconds },
                            set: { appSettings.translationPanelAutoHideSeconds = SettingsLogic.clampAutoHideSeconds($0) }
                        ),
                        range: SettingsLogic.autoHideSecondsRange
                    )
                }

                SettingsInfoRow(text: L10n.string("settings.shortcutExamples"))

                AppzAboutCard(
                    metadata: AppMetadata.current(),
                    owner: "quanghy-hub",
                    repo: "appz",
                    tagPrefix: "translat-z-"
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }

    private var languagePickerRow: some View {
        HStack(spacing: 8) {
            Picker("", selection: $manager.sourceLanguage) {
                ForEach(Language.allCases, id: \.self) { lang in
                    Text(lang.localizedName).tag(lang)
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
                    Text(lang.localizedName).tag(lang)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 90)
        }
    }
}
