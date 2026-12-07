import AppzUI
import SwiftUI
import TapMouseCore

func resolvedTrackpadGestureToggleEnabled(shouldEnable: Bool, canRun: Bool) -> Bool {
    shouldEnable && canRun
}

/// Shared toggle handling lives in `SettingsGestureToggle.swift`; this entry point is kept for the
/// trackpad gesture list (and its tests).
@MainActor
func handleTrackpadGestureToggle(
    gesture: TrackpadGestureID,
    shouldEnable: Bool,
    canRun: Bool,
    viewModel: SettingsViewModel
) {
    applyGestureToggle(gesture: gesture, shouldEnable: shouldEnable, canRun: canRun, viewModel: viewModel)
}

struct SettingsTrackpadView: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        AppzSettingsSplitLayout {
            AppzSettingsSidebarList(items: TrackpadFingerCount.allCases, selection: sidebarSelection) { fingerCount in
                let activeCount = activeBasicTrackpadGestureCount(for: fingerCount)

                AppzSettingsSidebarRow(
                    title: fingerCount.displayName,
                    subtitle: activeCount > 0 ? "\(activeCount) active" : "None active",
                    icon: "hand.point.up.left",
                    badge: activeCount
                )
            }
        } detail: {
            detailHeader
            detailContent
        }
    }

    private var sidebarSelection: Binding<TrackpadFingerCount?> {
        Binding(
            get: { viewModel.selectedFingerCount },
            set: { newValue in
                if let newValue {
                    viewModel.selectedFingerCount = newValue
                }
            }
        )
    }

    private var detailHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            AppzSettingsDetailHeader(
                title: "\(viewModel.selectedFingerCount.displayName) Gestures",
                subtitle: "Profile: \(viewModel.config.trackpad.profileName)",
                info: infoText
            )

            HStack(spacing: 12) {
                Toggle("Trackpad gestures", isOn: Binding(
                    get: { viewModel.config.trackpad.runtimeEnabled },
                    set: { newValue in
                        viewModel.mutateConfig { $0.trackpad.setRuntimeEnabled(newValue) }
                    }
                ))
                .toggleStyle(.switch)

                Spacer()

                TrackpadCaptureModePicker(viewModel: viewModel)
            }
            .font(AppzSettingsMetrics.subtitleFont)
        }
    }

    private var infoText: String {
        let status = viewModel.trackpadGestureController?.runtimeStatusText() ?? "Trackpad runtime not started"
        return "\(status). Private raw touch handles taps, swipes, and edge gestures; gestures marked Later still need a dedicated recognizer before they can run."
    }

    @ViewBuilder
    private var detailContent: some View {
        let definitions = TrackpadGestureCatalog.basicDefinitions(for: viewModel.selectedFingerCount)

        ForEach(TrackpadGestureCategory.allCases, id: \.self) { category in
            if category != .edge {
                let categoryDefinitions = definitions.filter { $0.gesture.kind.category == category }
                if !categoryDefinitions.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        AppzSettingsSectionLabel(title: category.displayName)

                        ForEach(categoryDefinitions, id: \.gesture) { definition in
                            trackpadGestureRow(for: definition)
                        }
                    }
                    .padding(.top, 4)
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
                    viewModel.mutateConfig {
                        $0.trackpad.upsertMapping(
                            gesture: gesture,
                            enabled: canRun,
                            action: action
                        )
                    }
                }
            },
            clearAction: {
                viewModel.mutateConfig { config in
                    if gesture.nativeDefault == nil {
                        config.trackpad.clearAction(for: gesture)
                    } else {
                        config.trackpad.resetToSystemDefault(for: gesture)
                    }
                }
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
