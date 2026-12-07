import AppzUI
import Combine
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

/// Observable snapshot of the trackpad controller's runtime status.
///
/// `TrackpadGestureController` is not observable and the raw-touch recognizer changes state
/// without posting notifications, so reading it directly from the header went stale. This view
/// model is refreshed while the header is visible and publishes only when the text changes.
final class TrackpadRuntimeStatusViewModel: ObservableObject {
    @Published private(set) var statusText: String

    init(statusText: String = "Bàn di chuột chưa khởi động") {
        self.statusText = statusText
    }

    func update(_ text: String) {
        guard text != statusText else { return }
        statusText = text
    }
}

struct SettingsTrackpadView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @StateObject private var runtimeStatus = TrackpadRuntimeStatusViewModel()

    private let statusRefreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        AppzSettingsSplitLayout {
            AppzSettingsSidebarList(items: TrackpadFingerCount.allCases, selection: sidebarSelection) { fingerCount in
                let activeCount = activeBasicTrackpadGestureCount(for: fingerCount)

                AppzSettingsSidebarRow(
                    title: fingerCount.displayName,
                    subtitle: activeCount > 0 ? "\(activeCount) đang hoạt động" : "Không hoạt động",
                    icon: "hand.point.up.left",
                    badge: activeCount
                )
            }
        } detail: {
            detailHeader
            detailContent
        }
        .onAppear { refreshRuntimeStatus() }
        .onReceive(statusRefreshTimer) { _ in refreshRuntimeStatus() }
    }

    private func refreshRuntimeStatus() {
        runtimeStatus.update(localizedRuntimeStatus(viewModel.trackpadGestureController?.runtimeStatusText()))
    }

    /// The controller keeps its diagnostic status in English for logs and tests; the settings
    /// window shows the Vietnamese wording instead.
    private func localizedRuntimeStatus(_ text: String?) -> String {
        guard let text else { return "Bàn di chuột chưa khởi động" }
        switch text {
        case "Trackpad runtime not started":
            return "Bàn di chuột chưa khởi động"
        case "Private raw touch: stopped":
            return "Private raw touch: đã dừng"
        case "Private raw touch: running":
            return "Private raw touch: đang chạy"
        case "Public listener: system swipe events only":
            return "Bộ lắng nghe công khai: chỉ sự kiện vuốt hệ thống"
        case "Private raw touch unavailable: required private multitouch symbols are missing":
            return "Private raw touch không khả dụng: thiếu ký hiệu multitouch riêng tư cần thiết"
        case "Private raw touch unavailable: no multitouch trackpad devices were found":
            return "Private raw touch không khả dụng: không tìm thấy thiết bị bàn di chuột multitouch"
        default:
            let unavailablePrefix = "Private raw touch unavailable: "
            if text.hasPrefix(unavailablePrefix) {
                return "Private raw touch không khả dụng: " + text.dropFirst(unavailablePrefix.count)
            }
            return text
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
        VStack(alignment: .leading, spacing: AppzSettingsMetrics.sectionSpacing) {
            AppzSettingsDetailHeader(
                title: "Cử chỉ \(viewModel.selectedFingerCount.displayName)",
                subtitle: "Hồ sơ: \(viewModel.config.trackpad.profileName)",
                info: infoText
            )

            HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                Toggle("Cử chỉ bàn di chuột", isOn: Binding(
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
        "\(runtimeStatus.statusText). Private raw touch xử lý chạm, vuốt và cử chỉ vùng cạnh."
    }

    @ViewBuilder
    private var detailContent: some View {
        let definitions = TrackpadGestureCatalog.basicDefinitions(for: viewModel.selectedFingerCount)

        if !viewModel.config.trackpad.runtimeEnabled {
            runtimeOffBanner
        }

        ForEach(TrackpadGestureCategory.allCases, id: \.self) { category in
            if category != .edge {
                let categoryDefinitions = definitions.filter { $0.gesture.kind.category == category }
                if !categoryDefinitions.isEmpty {
                    VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                        AppzSettingsSectionLabel(title: category.displayName)

                        ForEach(categoryDefinitions, id: \.gesture) { definition in
                            trackpadGestureRow(for: definition)
                        }
                    }
                    .padding(.top, AppzSettingsMetrics.rowSpacing)
                }
            }
        }
    }

    private var runtimeOffBanner: some View {
        HStack(alignment: .top, spacing: AppzSettingsMetrics.rowSpacing) {
            Image(systemName: "pause.circle.fill")
                .foregroundColor(.orange)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Cử chỉ bàn di chuột đang tắt")
                    .font(AppzSettingsMetrics.rowTitleFont)

                Text("Các dòng vẫn chỉnh được, nhưng sẽ không chạy cho đến khi bật lại Cử chỉ bàn di chuột.")
                    .font(AppzSettingsMetrics.captionFont)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(AppzSettingsMetrics.rowSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AppzSettingsMetrics.cardCornerRadius)
                .fill(Color.orange.opacity(0.12))
        )
        .accessibilityElement(children: .combine)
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
