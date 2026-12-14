import AppzUI
import SwiftUI
import TapMouseCore

struct SettingsMouseView: View {
    @ObservedObject var viewModel: SettingsViewModel
    // #8: selection was a dead-ish VM property; it is purely local view state now.
    @State private var selectedPrimaryButton: MouseButton = .button3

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
            get: { selectedPrimaryButton },
            set: { newValue in
                if let newValue {
                    selectedPrimaryButton = newValue
                }
            }
        )
    }

    @ViewBuilder
    private var detailHeader: some View {
        let button = selectedPrimaryButton
        let layer = viewModel.config.holdCombo.layer(for: button) ?? HoldLayer(primaryButton: button, enabled: false)

        VStack(alignment: .leading, spacing: AppzSettingsMetrics.sectionSpacing) {
            AppzSettingsDetailHeader(
                title: button.displayName,
                subtitle: "Hành động bấm và phím tắt giữ bổ trợ cho nút này."
            )

            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                Toggle("Dùng làm phím bổ trợ giữ", isOn: Binding(
                    get: { layer.enabled },
                    set: { newValue in
                        _ = viewModel.togglePrimaryModifier(button: button, enabled: newValue)
                    }
                ))
                .toggleStyle(.switch)
            }
            .font(AppzSettingsMetrics.subtitleFont)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        let button = selectedPrimaryButton

        VStack(alignment: .leading, spacing: AppzSettingsMetrics.sectionSpacing) {
            AppzSettingsCard(title: "Hành động bấm nút", icon: "cursorarrow.click.2") {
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
                .padding(.vertical, AppzSettingsMetrics.rowSpacing)
            }

            AppzSettingsCard(title: "Nút", icon: "computermouse") {
                VStack(spacing: AppzSettingsMetrics.rowSpacing) {
                    ForEach(SecondaryInputCatalog.buttonInputs(excluding: button), id: \.self) { input in
                        secondaryRow(for: input, primaryButton: button)
                    }
                }
                .padding(.vertical, AppzSettingsMetrics.rowSpacing)
            }

            AppzSettingsCard(title: "Cuộn", icon: "arrow.up.and.down") {
                VStack(spacing: AppzSettingsMetrics.rowSpacing) {
                    ForEach(SecondaryInputCatalog.scrollInputs, id: \.self) { input in
                        secondaryRow(for: input, primaryButton: button)
                    }
                }
                .padding(.vertical, AppzSettingsMetrics.rowSpacing)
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
            parts.append("Phím bổ trợ giữ")
        }
        let holdCount = layer.activeMappings.count
        if holdCount > 0 {
            parts.append("\(holdCount) phím tắt giữ")
        }
        let actionCount = profile.activeMappings.count
        if actionCount > 0 {
            parts.append("\(actionCount) hành động bấm")
        }
        return parts.isEmpty ? "Chưa có hành động" : parts.joined(separator: " · ")
    }
}
