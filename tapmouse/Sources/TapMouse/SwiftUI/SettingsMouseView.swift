import AppzUI
import SwiftUI
import TapMouseCore

struct SettingsMouseView: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        AppzSettingsSplitLayout {
            AppzSettingsSidebarList(items: ActionCatalog.primaryButtons, selection: sidebarSelection) { button in
                let layer = viewModel.config.holdCombo.layer(for: button) ?? HoldLayer(primaryButton: button, enabled: false)
                let profile = viewModel.config.buttonActions.profile(for: button) ?? ButtonActionProfile(button: button)

                AppzSettingsSidebarRow(
                    title: button.displayName,
                    subtitle: summary(layer: layer, profile: profile),
                    icon: "computermouse",
                    badge: layer.activeMappings.count + profile.activeMappings.count
                )
            }
        } detail: {
            detailHeader
            detailContent
        }
    }

    private var sidebarSelection: Binding<MouseButton?> {
        Binding(
            get: { viewModel.selectedPrimaryButton },
            set: { newValue in
                if let newValue {
                    viewModel.selectedPrimaryButton = newValue
                }
            }
        )
    }

    @ViewBuilder
    private var detailHeader: some View {
        let button = viewModel.selectedPrimaryButton
        let layer = viewModel.config.holdCombo.layer(for: button) ?? HoldLayer(primaryButton: button, enabled: false)

        VStack(alignment: .leading, spacing: 12) {
            AppzSettingsDetailHeader(
                title: button.displayName,
                subtitle: "Click actions and hold-modifier shortcuts for this button."
            )

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Use as hold modifier", isOn: Binding(
                    get: { layer.enabled },
                    set: { newValue in
                        _ = viewModel.togglePrimaryModifier(button: button, enabled: newValue)
                    }
                ))
                .toggleStyle(.switch)

                Toggle("Block original input while holding", isOn: Binding(
                    get: { viewModel.config.holdCombo.blockOriginalSecondaryInput },
                    set: { newValue in
                        viewModel.mutateConfig { $0.holdCombo.blockOriginalSecondaryInput = newValue }
                    }
                ))
                .toggleStyle(.switch)
                .help("Stops the original click or scroll from reaching the app while the hold combo is active.")
            }
            .font(AppzSettingsMetrics.subtitleFont)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        let button = viewModel.selectedPrimaryButton

        VStack(alignment: .leading, spacing: 16) {
            AppzSettingsCard(title: "Button Click Actions", icon: "cursorarrow.click.2") {
                VStack(spacing: AppzSettingsMetrics.rowSpacing) {
                    ForEach(ButtonTrigger.allCases, id: \.self) { trigger in
                        let mapping = viewModel.config.buttonActions
                            .mapping(button: button, trigger: trigger) ?? ButtonActionMapping(trigger: trigger)
                        ShortcutMappingRowView(
                            title: trigger.displayName,
                            isEnabled: mapping.enabled,
                            actionText: mapping.effectiveAction?.displayString(),
                            toggleAction: { enabled in
                                viewModel.mutateConfig {
                                    $0.buttonActions.upsertMapping(
                                        button: button,
                                        trigger: trigger,
                                        enabled: enabled,
                                        action: mapping.effectiveAction
                                    )
                                }
                            },
                            recordAction: {
                                viewModel.showActionPicker { action in
                                    viewModel.mutateConfig {
                                        $0.buttonActions.upsertMapping(
                                            button: button,
                                            trigger: trigger,
                                            enabled: action?.isExecutable == true,
                                            action: action
                                        )
                                    }
                                }
                            },
                            clearAction: {
                                viewModel.mutateConfig {
                                    $0.buttonActions.clearShortcut(button: button, trigger: trigger)
                                }
                            }
                        )
                    }
                }
                .padding(.vertical, 4)
            }

            AppzSettingsCard(title: "Buttons", icon: "computermouse") {
                VStack(spacing: AppzSettingsMetrics.rowSpacing) {
                    ForEach(SecondaryInputCatalog.buttonInputs(excluding: button), id: \.self) { input in
                        secondaryRow(for: input, primaryButton: button)
                    }
                }
                .padding(.vertical, 4)
            }

            AppzSettingsCard(title: "Scroll", icon: "arrow.up.and.down") {
                VStack(spacing: AppzSettingsMetrics.rowSpacing) {
                    ForEach(SecondaryInputCatalog.scrollInputs, id: \.self) { input in
                        secondaryRow(for: input, primaryButton: button)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func secondaryRow(for input: SecondaryInput, primaryButton: MouseButton) -> some View {
        let mapping = viewModel.config.holdCombo.mapping(primaryButton: primaryButton, secondary: input) ?? SecondaryMapping(secondary: input)
        return ShortcutMappingRowView(
            title: input.displayName,
            isEnabled: mapping.enabled,
            actionText: mapping.effectiveAction?.displayString(),
            toggleAction: { enabled in
                viewModel.mutateConfig {
                    $0.holdCombo.upsertMapping(primaryButton: primaryButton, secondary: input, enabled: enabled, action: mapping.effectiveAction)
                }
            },
            recordAction: {
                viewModel.showActionPicker { action in
                    viewModel.mutateConfig {
                        $0.holdCombo.upsertMapping(
                            primaryButton: primaryButton,
                            secondary: input,
                            enabled: action?.isExecutable == true,
                            action: action
                        )
                    }
                }
            },
            clearAction: {
                viewModel.mutateConfig {
                    $0.holdCombo.clearShortcut(primaryButton: primaryButton, secondary: input)
                }
            }
        )
    }

    private func summary(layer: HoldLayer, profile: ButtonActionProfile) -> String {
        var parts: [String] = []
        if layer.enabled {
            parts.append("Hold modifier")
        }
        let holdCount = layer.activeMappings.count
        if holdCount > 0 {
            parts.append("\(holdCount) hold \(holdCount == 1 ? "shortcut" : "shortcuts")")
        }
        let actionCount = profile.activeMappings.count
        if actionCount > 0 {
            parts.append("\(actionCount) click \(actionCount == 1 ? "action" : "actions")")
        }
        return parts.isEmpty ? "No actions" : parts.joined(separator: " · ")
    }
}
