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
        viewModel.showInlineError("\(gesture.displayName) is saved in the profile, but the selected capture mode cannot run it yet.")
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
