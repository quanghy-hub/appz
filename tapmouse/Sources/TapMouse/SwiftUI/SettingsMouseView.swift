import AppzUI
import SwiftUI
import TapMouseCore

struct SettingsMouseView: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(ActionCatalog.primaryButtons, id: \.self) { button in
                        let layer = viewModel.config.holdCombo.layer(for: button) ?? HoldLayer(primaryButton: button, enabled: false)
                        let profile = viewModel.config.buttonActions.profile(for: button) ?? ButtonActionProfile(button: button)

                        PrimaryCardView(
                            button: button,
                            layer: layer,
                            actionProfile: profile,
                            isSelected: viewModel.selectedPrimaryButton == button,
                            action: {
                                viewModel.selectedPrimaryButton = button
                            }
                        )
                    }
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

    @ViewBuilder
    private var detailHeader: some View {
        let button = viewModel.selectedPrimaryButton
        let layer = viewModel.config.holdCombo.layer(for: button) ?? HoldLayer(primaryButton: button, enabled: false)

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Hold \(button.displayName)")
                    .font(.system(size: 21, weight: .bold))
                Spacer()
                Toggle("Use as modifier", isOn: Binding(
                    get: { layer.enabled },
                    set: { newValue in
                        if newValue, button.needsPrimaryWarning, !viewModel.confirmRiskyPrimaryButton(button) {
                            return
                        }
                        var newConfig = viewModel.config
                        newConfig.holdCombo.setLayerEnabled(newValue, for: button)
                        viewModel.config = newConfig
                    }
                ))
            }

            Toggle("Block original secondary input while combo is active", isOn: Binding(
                get: { viewModel.config.holdCombo.blockOriginalSecondaryInput },
                set: { newValue in
                    var newConfig = viewModel.config
                    newConfig.holdCombo.blockOriginalSecondaryInput = newValue
                    viewModel.config = newConfig
                }
            ))
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        let button = viewModel.selectedPrimaryButton

        VStack(alignment: .leading, spacing: 16) {
            AppzSettingsCard(title: "Button Click Actions", icon: "cursorarrow.click.2") {
                VStack(spacing: 8) {
                    ForEach(ButtonTrigger.allCases, id: \.self) { trigger in
                        let mapping = viewModel.config.buttonActions
                            .mapping(button: button, trigger: trigger) ?? ButtonActionMapping(trigger: trigger)
                        ButtonActionRowView(
                            trigger: trigger,
                            mapping: mapping,
                            toggleAction: { enabled in
                                var newConfig = viewModel.config
                                newConfig.buttonActions.upsertMapping(
                                    button: button,
                                    trigger: trigger,
                                    enabled: enabled,
                                    action: mapping.effectiveAction
                                )
                                viewModel.config = newConfig
                            },
                            recordAction: {
                                viewModel.showActionPicker { action in
                                    var newConfig = viewModel.config
                                    newConfig.buttonActions.upsertMapping(
                                        button: button,
                                        trigger: trigger,
                                        enabled: action?.isExecutable == true,
                                        action: action
                                    )
                                    viewModel.config = newConfig
                                }
                            },
                            clearAction: {
                                var newConfig = viewModel.config
                                newConfig.buttonActions.clearShortcut(button: button, trigger: trigger)
                                viewModel.config = newConfig
                            }
                        )
                    }
                }
                .padding(.vertical, 4)
            }

            AppzSettingsCard(title: "Buttons", icon: "computermouse") {
                VStack(spacing: 8) {
                    ForEach(SecondaryInputCatalog.buttonInputs(excluding: button), id: \.self) { input in
                        secondaryRow(for: input, primaryButton: button)
                    }
                }
                .padding(.vertical, 4)
            }

            AppzSettingsCard(title: "Scroll", icon: "arrow.up.and.down") {
                VStack(spacing: 8) {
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
        return MappingRowView(
            secondary: input,
            mapping: mapping,
            toggleAction: { enabled in
                var newConfig = viewModel.config
                newConfig.holdCombo.upsertMapping(primaryButton: primaryButton, secondary: input, enabled: enabled, action: mapping.effectiveAction)
                viewModel.config = newConfig
            },
            recordAction: {
                viewModel.showActionPicker { action in
                    var newConfig = viewModel.config
                    newConfig.holdCombo.upsertMapping(
                        primaryButton: primaryButton,
                        secondary: input,
                        enabled: action?.isExecutable == true,
                        action: action
                    )
                    viewModel.config = newConfig
                }
            },
            clearAction: {
                var newConfig = viewModel.config
                newConfig.holdCombo.clearShortcut(primaryButton: primaryButton, secondary: input)
                viewModel.config = newConfig
            }
        )
    }
}
