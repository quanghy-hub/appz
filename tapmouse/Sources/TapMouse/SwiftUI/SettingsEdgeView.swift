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
                    subtitle: activeCount > 0 ? "\(activeCount) đang hoạt động" : "Không hoạt động",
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
            subtitle: "Cử chỉ vuốt và giữ hai ngón từ vị trí bắt đầu này."
        )
    }

    @ViewBuilder
    private var detailContent: some View {
        let position = viewModel.selectedSpecialPosition

        let swipes: [(finger: TrackpadFingerCount, swipeKind: TrackpadGestureKind, detail: String)] = [
            (.one, .edgeSwipeRight, "Vuốt một ngón từ vị trí này sang phải."),
            (.one, .edgeSwipeLeft, "Vuốt một ngón từ vị trí này sang trái."),
            (.one, .edgeSwipeDown, "Vuốt một ngón từ vị trí này xuống dưới."),
            (.one, .edgeSwipeUp, "Vuốt một ngón từ vị trí này lên trên.")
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
                detail: "Giữ hai ngón tại vị trí này."
            )
        ]

        VStack(alignment: .leading, spacing: AppzSettingsMetrics.sectionSpacing) {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                AppzSettingsSectionLabel(title: "Vuốt")
                ForEach(swipeDefs, id: \.gesture) { definition in
                    trackpadGestureRow(for: definition)
                }
            }

            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                AppzSettingsSectionLabel(title: "Giữ hai ngón")
                ForEach(holdDefs, id: \.gesture) { definition in
                    trackpadGestureRow(for: definition)
                }
            }
        }
        .padding(.top, AppzSettingsMetrics.rowSpacing)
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

    /// Compact sidebar name; the mini trackpad already shows which edge it is.
    private func zoneShortTitle(for kind: TrackpadGestureKind) -> String {
        switch kind {
        case .leftEdgeForceTop: "Trái · trên"
        case .leftEdgeForceBottom: "Trái · dưới"
        case .topEdgeForceLeft: "Trên · trái"
        case .topEdgeForceCenterLeft: "Trên · giữa"
        case .topEdgeForceRight: "Trên · phải"
        case .bottomEdgeForceLeft: "Dưới · trái"
        case .bottomEdgeForceCenterLeft: "Dưới · giữa"
        case .bottomEdgeForceRight: "Dưới · phải"
        default: kind.displayName
        }
    }

    /// Full, readable zone name for the detail header: position on the edge first, direction second.
    private func zoneTitle(for kind: TrackpadGestureKind) -> String {
        switch kind {
        case .leftEdgeForceTop: "Cạnh trái · trên"
        case .leftEdgeForceBottom: "Cạnh trái · dưới"
        case .topEdgeForceLeft: "Cạnh trên · trái"
        case .topEdgeForceCenterLeft: "Cạnh trên · giữa-trái"
        case .topEdgeForceRight: "Cạnh trên · phải"
        case .bottomEdgeForceLeft: "Cạnh dưới · trái"
        case .bottomEdgeForceCenterLeft: "Cạnh dưới · giữa-trái"
        case .bottomEdgeForceRight: "Cạnh dưới · phải"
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
