import SwiftUI
import TapMouseCore

/// Single canonical implementation behind both gesture toggle call sites
/// (`handleTrackpadGestureToggle` for the gesture list, `handleEdgeGestureToggle` for edge zones).
///
/// Behaviour (previously duplicated and diverged between the two screens):
/// 1. enabling a gesture whose capture mode cannot run it → inline error + `objectWillChange` reset;
/// 2. enabling a gesture that has no executable action yet → action picker instead of blocking;
/// 3. otherwise persist the mapping, enabled only when it can actually run.
@MainActor
func applyGestureToggle(
    gesture: TrackpadGestureID,
    shouldEnable: Bool,
    canRun: Bool,
    viewModel: SettingsViewModel
) {
    let current = viewModel.config.trackpad.mapping(for: gesture)
    let action = current?.effectiveAction?.isExecutable == true
        ? current?.effectiveAction
        : TrackpadGestureCatalog.defaultAction(for: gesture)
    let hasExecutableAction = action?.isExecutable == true

    if shouldEnable, !canRun {
        viewModel.objectWillChange.send()
        viewModel.presentInlineError("\(gesture.displayName) đã được lưu trong hồ sơ, nhưng chế độ bắt đã chọn chưa thể chạy nó.")
        return
    }

    if shouldEnable, canRun, !hasExecutableAction {
        viewModel.showActionPicker { chosenAction in
            guard let chosenAction, chosenAction.isExecutable else {
                viewModel.objectWillChange.send()
                return
            }
            viewModel.mutateConfig {
                $0.trackpad.upsertMapping(gesture: gesture, enabled: canRun, action: chosenAction)
            }
        }
        return
    }

    viewModel.mutateConfig {
        $0.trackpad.upsertMapping(
            gesture: gesture,
            enabled: resolvedTrackpadGestureToggleEnabled(shouldEnable: shouldEnable, canRun: canRun) && hasExecutableAction,
            action: action
        )
    }
}

/// #22: single trackpad/edge gesture row (was duplicated in SettingsTrackpadView + SettingsEdgeView).
@MainActor
@ViewBuilder
func trackpadGestureRow(
    viewModel: SettingsViewModel,
    definition: TrackpadGestureDefinition,
    recordErrorWhenCannotRun: Bool = false
) -> some View {
    let gesture = definition.gesture
    let mapping = viewModel.config.trackpad.mapping(for: gesture) ?? TrackpadGestureMapping(gesture: gesture)
    let canRun = viewModel.gestureCanRunInSelectedMode(gesture)

    TrackpadGestureRowView(
        definition: definition,
        mapping: mapping,
        canRun: canRun,
        toggleAction: { shouldEnable in
            applyGestureToggle(gesture: gesture, shouldEnable: shouldEnable, canRun: canRun, viewModel: viewModel)
        },
        recordAction: {
            viewModel.showActionPicker { action in
                guard let action, action.isExecutable else { return }
                viewModel.mutateConfig {
                    $0.trackpad.upsertMapping(gesture: gesture, enabled: canRun, action: action)
                }
                if recordErrorWhenCannotRun, !canRun {
                    viewModel.presentInlineError(
                        "\(gesture.displayName) đã hiển thị hành động đã chọn, nhưng vẫn bị tắt vì chế độ bắt đã chọn chưa thể chạy nó."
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
