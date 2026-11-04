import SwiftUI
import TapMouseCore

struct SettingsEdgeView: View {
    @ObservedObject var viewModel: SettingsViewModel

    /// We can define it here if we want to remove it from SettingsWindowController later
    private let specialPositionBaseDefinitions: [TrackpadGestureDefinition] = [
        TrackpadGestureDefinition(gesture: TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop), detail: ""),
        TrackpadGestureDefinition(gesture: TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceBottom), detail: ""),
        TrackpadGestureDefinition(gesture: TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceLeft), detail: ""),
        TrackpadGestureDefinition(gesture: TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceCenterLeft), detail: ""),
        TrackpadGestureDefinition(gesture: TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceRight), detail: ""),
        TrackpadGestureDefinition(gesture: TrackpadGestureID(fingerCount: .one, kind: .bottomEdgeForceLeft), detail: ""),
        TrackpadGestureDefinition(gesture: TrackpadGestureID(fingerCount: .one, kind: .bottomEdgeForceCenterLeft), detail: ""),
        TrackpadGestureDefinition(gesture: TrackpadGestureID(fingerCount: .one, kind: .bottomEdgeForceRight), detail: "")
    ]

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Edge Zones")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.secondary)
                        Text("Select a trackpad starting position to configure its 8 swipe gestures.")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, 8)

                    ForEach(specialPositionBaseDefinitions, id: \.gesture.kind) { definition in
                        SpecialPositionCardView(
                            definition: definition,
                            captureMode: viewModel.config.trackpad.captureMode,
                            activeGestureCount: activeScopedSpecialPositionCount(for: definition.gesture.kind),
                            isSelected: viewModel.selectedSpecialPosition == definition.gesture.kind,
                            action: {
                                viewModel.selectedSpecialPosition = definition.gesture.kind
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
        VStack(alignment: .leading, spacing: 3) {
            Text("Special Zone Gestures")
                .font(.system(size: 21, weight: .bold))
            Text("Configure 4 swipe directions plus 2-finger hold for this zone.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        let position = viewModel.selectedSpecialPosition

        let swipes: [(finger: TrackpadFingerCount, swipeKind: TrackpadGestureKind, detail: String)] = [
            (.one, .edgeSwipeRight, "One-finger swipe from this position toward the right."),
            (.one, .edgeSwipeLeft, "One-finger swipe from this position toward the left."),
            (.one, .edgeSwipeDown, "One-finger swipe from this position downward."),
            (.one, .edgeSwipeUp, "One-finger swipe from this position upward.")
        ]

        let swipeDefs = swipes.map { swipe in
            TrackpadGestureDefinition(
                gesture: TrackpadGestureID(fingerCount: swipe.finger, kind: position, edgeScope: swipe.swipeKind),
                detail: swipe.detail
            )
        }

        let holdDefs = [
            TrackpadGestureDefinition(
                gesture: TrackpadGestureID(fingerCount: .two, kind: position, edgeScope: .longPress),
                detail: "Two-finger hold in this position."
            )
        ]

        VStack(alignment: .leading, spacing: 12) {
            ForEach(swipeDefs + holdDefs, id: \.gesture) { definition in
                trackpadGestureRow(for: definition)
            }
        }
        .padding(.top, 8)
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
                handleEdgeGestureToggle(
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

                    if !canRun {
                        viewModel
                            .showInlineError(
                                "\(gesture.displayName) now shows the selected action, but it stays disabled because the selected capture mode cannot run it yet."
                            )
                    }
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

    private func activeScopedSpecialPositionCount(for positionKind: TrackpadGestureKind) -> Int {
        let gestures = [
            TrackpadGestureID(fingerCount: .one, kind: positionKind, edgeScope: .edgeSwipeRight),
            TrackpadGestureID(fingerCount: .one, kind: positionKind, edgeScope: .edgeSwipeLeft),
            TrackpadGestureID(fingerCount: .one, kind: positionKind, edgeScope: .edgeSwipeDown),
            TrackpadGestureID(fingerCount: .one, kind: positionKind, edgeScope: .edgeSwipeUp),
            TrackpadGestureID(fingerCount: .two, kind: positionKind, edgeScope: .longPress)
        ]
        return gestures.filter { gesture in
            viewModel.config.trackpad.mapping(for: gesture)?.isActive == true
        }.count
    }
}

@MainActor
func handleEdgeGestureToggle(
    gesture: TrackpadGestureID,
    shouldEnable: Bool,
    canRun: Bool,
    viewModel: SettingsViewModel
) {
    let current = viewModel.config.trackpad.mapping(for: gesture)
    let action = current?.effectiveAction?.isExecutable == true ? current?.effectiveAction : TrackpadGestureCatalog
        .defaultAction(for: gesture)

    if shouldEnable, !canRun {
        viewModel.objectWillChange.send()
        viewModel.showInlineError("\(gesture.displayName) is saved in the profile, but the selected capture mode cannot run it yet.")
        return
    }
    if shouldEnable, canRun, action?.isExecutable != true {
        // No action yet: open picker so user can set it up instead of blocking.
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
        enabled: shouldEnable && canRun && action?.isExecutable == true,
        action: action
    )
    viewModel.config = newConfig
}
