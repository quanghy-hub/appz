import AppKit
import AppzUI
import SwiftUI

/// Settings tab for the opt-in Dictation module. Dictation stays off (and
/// registers no hotkey / prompts for no permission) until the toggle is on.
struct DictationSettingsTab: View {
    let dictationModule: DictationModule?

    var body: some View {
        if let dictationModule {
            DictationSettingsTabContent(
                preferences: dictationModule.preferences,
                permissions: dictationModule.permissions
            )
        } else {
            // Previews/tests without an injected module.
            Text(L10n.string("dictation.unavailableInContext"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct DictationSettingsTabContent: View {
    @ObservedObject var preferences: DictationPreferences
    let permissions: DictationPermissions

    var body: some View {
        VStack(alignment: .leading, spacing: AppzSettingsMetrics.sectionSpacing) {
            AppzSettingsCard(title: L10n.string("settings.tab.dictation"), icon: "mic.fill") {
                AppzSettingsRow(
                    title: L10n.string("dictation.enable.title"),
                    subtitle: L10n.string("dictation.enable.subtitle")
                ) {
                    Toggle("", isOn: $preferences.enabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(L10n.string("dictation.enable.title"))
                        .accessibilityValue(preferences.enabled ? L10n.string("dictation.enable.on") : L10n.string("dictation.enable.off"))
                }
            }

            if preferences.enabled {
                let child = DictationSettingsView(preferences: preferences, permissions: permissions)
                child
                    .onAppear { child.loadInitialData() }
                    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in child.loadKeys() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
