import AppzFoundation
import AppzUI
import SwiftUI
import TapMouseCore

@MainActor
protocol LaunchAtLoginControlling {
    func setEnabled(_ enabled: Bool) throws
}

extension LaunchAtLoginManager: LaunchAtLoginControlling {}

@MainActor
func applyLaunchAtLoginToggle(
    newValue: Bool,
    config: inout AppConfig,
    controller: LaunchAtLoginControlling = LaunchAtLoginManager.shared,
    onError: (Error) -> Void
) {
    let previousValue = config.general.launchAtLogin
    config.general.launchAtLogin = newValue

    do {
        try controller.setEnabled(newValue)
    } catch {
        config.general.launchAtLogin = previousValue
        onError(error)
    }
}

/// Tuning tab shell: the summary column plus the detail header. The individual detail
/// sections live in `SettingsTuningSections.swift`, the numeric controls in `SettingsTuningControls.swift`.
struct SettingsTuningView: View {
    @ObservedObject var viewModel: SettingsViewModel

    private let groups: [SettingsDetailGroup] = [.general, .mouse, .trackpad, .backupRestore]

    var body: some View {
        AppzSettingsSplitLayout {
            AppzSettingsSidebarList(items: groups, selection: sidebarSelection) { group in
                AppzSettingsSidebarRow(
                    title: title(for: group),
                    subtitle: value(for: group),
                    icon: icon(for: group)
                )
            }
        } detail: {
            detailHeader
            detailContent
        }
    }

    private var sidebarSelection: Binding<SettingsDetailGroup?> {
        Binding(
            get: { viewModel.selectedSettingsDetailGroup },
            set: { newValue in
                if let newValue {
                    viewModel.selectedSettingsDetailGroup = newValue
                }
            }
        )
    }

    private func title(for group: SettingsDetailGroup) -> String {
        switch group {
        case .general: "General"
        case .mouse: "Mouse"
        case .trackpad: "Trackpad"
        case .backupRestore: "Backup & Restore"
        }
    }

    private func icon(for group: SettingsDetailGroup) -> String {
        switch group {
        case .general: "gearshape"
        case .mouse: "computermouse"
        case .trackpad: "hand.point.up.left"
        case .backupRestore: "arrow.triangle.2.circlepath"
        }
    }

    private func value(for group: SettingsDetailGroup) -> String {
        switch group {
        case .general:
            viewModel.config.general.launchAtLogin ? "Launch at login: On" : "Launch at login: Off"
        case .mouse:
            viewModel.config.mouseScroll.verticalScrollMode.displayName
        case .trackpad:
            "Swipe \(viewModel.config.trackpad.tuning.rawSwipeDistancePermille) / Tap \(viewModel.config.trackpad.tuning.tapMovementThresholdPermille)"
        case .backupRestore:
            "JSON settings"
        }
    }

    private var detailHeader: some View {
        let titleText: String
        let subtitleText: String

        switch viewModel.selectedSettingsDetailGroup {
        case .general:
            titleText = "General Settings"
            subtitleText = "Configure app startup and system integration behavior."
        case .mouse:
            titleText = "Mouse Settings"
            subtitleText = "Adjust button timing and mouse wheel behavior."
        case .trackpad:
            titleText = "Trackpad Settings"
            subtitleText = "Adjust tap, hold, swipe, and special zone behavior."
        case .backupRestore:
            titleText = "Backup & Restore"
            subtitleText = "Back up the full app configuration or restore it from a JSON file."
        }

        return AppzSettingsDetailHeader(title: titleText, subtitle: subtitleText)
    }

    private var detailContent: some View {
        Form {
            switch viewModel.selectedSettingsDetailGroup {
            case .general:
                generalSettings
                holdModifierSettings
            case .mouse:
                mouseSettings
            case .trackpad:
                trackpadSettings
            case .backupRestore:
                backupRestoreSettings
            }
        }
        .formStyle(.grouped)
    }

    /// Global hold-modifier option, moved out of the per-button Mouse tab so it is not mistaken
    /// for a setting of the selected button.
    private var holdModifierSettings: some View {
        Section(header: Text("Hold Modifier")) {
            Toggle("All buttons: block original input while holding", isOn: Binding(
                get: { viewModel.config.holdCombo.blockOriginalSecondaryInput },
                set: { newValue in
                    viewModel.mutateConfig { $0.holdCombo.blockOriginalSecondaryInput = newValue }
                }
            ))

            Text("Global option: stops the original click or scroll from reaching the app while any hold modifier is active.")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
    }
}
