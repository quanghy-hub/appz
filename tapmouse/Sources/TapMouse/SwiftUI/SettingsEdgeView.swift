import AppzUI
import SwiftUI
import TapMouseCore

/// Shared toggle handling lives in `SettingsGestureToggle.swift`; this entry point is kept for the
/// edge-zone gesture rows (and its tests).
@MainActor
func handleEdgeGestureToggle(
    gesture: TrackpadGestureID,
    shouldEnable: Bool,
    canRun: Bool,
    viewModel: SettingsViewModel
) {
    applyGestureToggle(gesture: gesture, shouldEnable: shouldEnable, canRun: canRun, viewModel: viewModel)
}

struct SettingsEdgeView: View {
    @ObservedObject var viewModel: SettingsViewModel

    private let specialPositions: [TrackpadGestureKind] = [
        .leftEdgeForceTop,
        .leftEdgeForceBottom,
        .topEdgeForceLeft,
        .topEdgeForceCenterLeft,
        .topEdgeForceRight,
        .bottomEdgeForceLeft,
        .bottomEdgeForceCenterLeft,
        .bottomEdgeForceRight
    ]

    var body: some View {
        AppzSettingsSplitLayout {
            AppzSettingsSidebarList(items: specialPositions, selection: sidebarSelection) { position in
                let activeCount = activeScopedSpecialPositionCount(for: position)

                AppzSettingsSidebarRow(
                    title: zoneShortTitle(for: position),
                    subtitle: activeCount > 0 ? "\(activeCount) active" : "None active",
                    leading: AnyView(MiniTrackpadView(position: position)),
                    badge: activeCount
                )
            }
        } detail: {
            detailHeader
            detailContent
        }
    }

    private var sidebarSelection: Binding<TrackpadGestureKind?> {
        Binding(
            get: { viewModel.selectedSpecialPosition },
            set: { newValue in
                if let newValue {
                    viewModel.selectedSpecialPosition = newValue
                }
            }
        )
    }

    private var detailHeader: some View {
        AppzSettingsDetailHeader(
            title: zoneTitle(for: viewModel.selectedSpecialPosition),
            subtitle: "Swipe gestures and two-finger hold from this starting position."
        )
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

        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                AppzSettingsSectionLabel(title: "Swipes")
                ForEach(swipeDefs, id: \.gesture) { definition in
                    trackpadGestureRow(for: definition)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                AppzSettingsSectionLabel(title: "Two-finger Hold")
                ForEach(holdDefs, id: \.gesture) { definition in
                    trackpadGestureRow(for: definition)
                }
            }
        }
        .padding(.top, 4)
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
                    viewModel.mutateConfig {
                        $0.trackpad.upsertMapping(
                            gesture: gesture,
                            enabled: canRun,
                            action: action
                        )
                    }

                    if !canRun {
                        viewModel
                            .showInlineError(
                                "\(gesture.displayName) now shows the selected action, but it stays disabled because the selected capture mode cannot run it yet."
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

    /// Compact sidebar name; the mini trackpad already shows which edge it is.
    private func zoneShortTitle(for kind: TrackpadGestureKind) -> String {
        switch kind {
        case .leftEdgeForceTop: "Left · top"
        case .leftEdgeForceBottom: "Left · bottom"
        case .topEdgeForceLeft: "Top · left"
        case .topEdgeForceCenterLeft: "Top · center"
        case .topEdgeForceRight: "Top · right"
        case .bottomEdgeForceLeft: "Bottom · left"
        case .bottomEdgeForceCenterLeft: "Bottom · center"
        case .bottomEdgeForceRight: "Bottom · right"
        default: kind.displayName
        }
    }

    /// Full, readable zone name for the detail header: position on the edge first, direction second.
    private func zoneTitle(for kind: TrackpadGestureKind) -> String {
        switch kind {
        case .leftEdgeForceTop: "Left edge · top"
        case .leftEdgeForceBottom: "Left edge · bottom"
        case .topEdgeForceLeft: "Top edge · left"
        case .topEdgeForceCenterLeft: "Top edge · center-left"
        case .topEdgeForceRight: "Top edge · right"
        case .bottomEdgeForceLeft: "Bottom edge · left"
        case .bottomEdgeForceCenterLeft: "Bottom edge · center-left"
        case .bottomEdgeForceRight: "Bottom edge · right"
        default: kind.displayName
        }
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
