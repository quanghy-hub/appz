import AppzFoundation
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

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 8) {
                    tuningSummaryCard(
                        title: "General",
                        value: viewModel.config.general.launchAtLogin ? "Launch at login: On" : "Launch at login: Off",
                        hint: "Startup and system integration",
                        group: .general
                    )
                    tuningSummaryCard(
                        title: "Mouse",
                        value: viewModel.config.mouseScroll.verticalScrollMode.displayName,
                        hint: "Buttons, wheel, scroll",
                        group: .mouse
                    )
                    tuningSummaryCard(
                        title: "Trackpad",
                        value: "Swipe \(viewModel.config.trackpad.tuning.rawSwipeDistancePermille) / Tap \(viewModel.config.trackpad.tuning.tapMovementThresholdPermille)",
                        hint: "Feel and special zones",
                        group: .trackpad
                    )
                    tuningSummaryCard(
                        title: "Backup & Restore",
                        value: "JSON settings",
                        hint: "Save or restore all settings",
                        group: .backupRestore
                    )
                }
                .padding()
            }
            .frame(width: 250)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    detailHeader
                    detailContent
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func tuningSummaryCard(title: String, value: String, hint: String, group: SettingsDetailGroup) -> some View {
        Button {
            viewModel.selectedSettingsDetailGroup = group
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                Text(value)
                    .font(.system(size: 12))
                    .foregroundColor(.primary)
                Text(hint)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(viewModel.selectedSettingsDetailGroup == group ? Color.accentColor.opacity(0.15) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(title), \(value), \(hint)"))
        .accessibilityAddTraits(viewModel.selectedSettingsDetailGroup == group ? [.isSelected] : [])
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

        return VStack(alignment: .leading, spacing: 3) {
            Text(titleText)
                .font(.system(size: 21, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(subtitleText)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var detailContent: some View {
        Form {
            switch viewModel.selectedSettingsDetailGroup {
            case .general:
                generalSettings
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
}
