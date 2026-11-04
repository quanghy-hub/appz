import SwiftUI
import TapMouseCore

func resolvedTrackpadGestureToggleEnabled(shouldEnable: Bool, canRun: Bool) -> Bool {
    shouldEnable && canRun
}

struct SettingsTrackpadView: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(TrackpadFingerCount.allCases, id: \.self) { fingerCount in
                        TrackpadFingerCardView(
                            fingerCount: fingerCount,
                            activeCount: activeBasicTrackpadGestureCount(for: fingerCount),
                            isSelected: viewModel.selectedFingerCount == fingerCount,
                            action: {
                                viewModel.selectedFingerCount = fingerCount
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

    private var detailHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(viewModel.selectedFingerCount.displayName) Gestures")
                        .font(.system(size: 21, weight: .bold))
                    Text("Profile: \(viewModel.config.trackpad.profileName)")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }

            HStack {
                Toggle("Enable trackpad actions", isOn: Binding(
                    get: { viewModel.config.trackpad.runtimeEnabled },
                    set: { newValue in
                        var newConfig = viewModel.config
                        newConfig.trackpad.setRuntimeEnabled(newValue)
                        viewModel.config = newConfig
                    }
                ))
            }

            Text(
                "\(viewModel.trackpadGestureController?.runtimeStatusText() ?? "Trackpad runtime not started"). Private raw touch handles taps, swipes, and edge gestures; gestures marked Later still need a dedicated recognizer before they can run."
            )
            .font(.system(size: 12))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        let definitions = TrackpadGestureCatalog.basicDefinitions(for: viewModel.selectedFingerCount)

        ForEach(TrackpadGestureCategory.allCases, id: \.self) { category in
            if category != .edge {
                let categoryDefinitions = definitions.filter { $0.gesture.kind.category == category }
                if !categoryDefinitions.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(category.displayName)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.secondary)

                        ForEach(categoryDefinitions, id: \.gesture) { definition in
                            trackpadGestureRow(for: definition)
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
    }

    private func trackpadGestureRow(for definition: TrackpadGestureDefinition) -> some View {
        let gesture = definition.gesture
        let mapping = viewModel.config.trackpad.mapping(for: gesture) ?? TrackpadGestureMapping(gesture: gesture)
        let canRun = viewModel.gestureCanRunInSelectedMode(gesture)

        return TrackpadGestureRowView(
            definition: definition,
            mapping: mapping,
            captureMode: viewModel.config.trackpad.captureMode,
            canRun: canRun,
            toggleAction: { shouldEnable in
                handleTrackpadGestureToggle(
                    gesture: gesture,
                    shouldEnable: shouldEnable,
                    canRun: canRun,
                    viewModel: viewModel
                )
            },
            recordAction: {
                viewModel.showActionPicker { action in
                    guard let action, action.isExecutable else { return }
                    var newConfig = viewModel.config
                    newConfig.trackpad.upsertMapping(
                        gesture: gesture,
                        enabled: canRun,
                        action: action
                    )
                    viewModel.config = newConfig
                }
            },
            clearAction: {
                var newConfig = viewModel.config
                if gesture.nativeDefault == nil {
                    newConfig.trackpad.clearAction(for: gesture)
                } else {
                    newConfig.trackpad.resetToSystemDefault(for: gesture)
                }
                viewModel.config = newConfig
            }
        )
    }

    private func activeBasicTrackpadGestureCount(for fingerCount: TrackpadFingerCount) -> Int {
        let gestures = Set(TrackpadGestureCatalog.basicDefinitions(for: fingerCount).map(\.gesture))
        return viewModel.config.trackpad.mappings.filter {
            gestures.contains($0.gesture) && $0.isActive && $0.gesture.canRun(captureMode: viewModel.config.trackpad.captureMode)
        }.count
    }
}

@MainActor
func handleTrackpadGestureToggle(
    gesture: TrackpadGestureID,
    shouldEnable: Bool,
    canRun: Bool,
    viewModel: SettingsViewModel
) {
    let current = viewModel.config.trackpad.mapping(for: gesture)
    let action = current?.effectiveAction?.isExecutable == true ? current?.effectiveAction : TrackpadGestureCatalog
        .defaultAction(for: gesture)

    if shouldEnable, action?.isExecutable != true {
        viewModel.showActionPicker { chosenAction in
            guard let chosenAction, chosenAction.isExecutable else {
                viewModel.objectWillChange.send()
                return
            }
            var updatedConfig = viewModel.config
            updatedConfig.trackpad.upsertMapping(
                gesture: gesture,
                enabled: canRun,
                action: chosenAction
            )
            viewModel.config = updatedConfig
        }
        return
    }

    var newConfig = viewModel.config
    newConfig.trackpad.upsertMapping(
        gesture: gesture,
        enabled: resolvedTrackpadGestureToggleEnabled(shouldEnable: shouldEnable, canRun: canRun),
        action: action
    )
    viewModel.config = newConfig
}
