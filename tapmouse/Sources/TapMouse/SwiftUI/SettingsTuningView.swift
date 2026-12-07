import AppzFoundation
import AppzUI
import SwiftUI
import TapMouseCore

@MainActor
protocol LaunchAtLoginControlling {
    func setEnabled(_ enabled: Bool) throws
}

extension LaunchAtLoginManager: LaunchAtLoginControlling {}

@MainActor
func applyLaunchAtLoginToggle(
    newValue: Bool,
    config: inout AppConfig,
    controller: LaunchAtLoginControlling = LaunchAtLoginManager.shared,
    onError: (Error) -> Void
) {
    let previousValue = config.general.launchAtLogin
    config.general.launchAtLogin = newValue

    do {
        try controller.setEnabled(newValue)
    } catch {
        config.general.launchAtLogin = previousValue
        onError(error)
    }
}

/// Tuning tab shell: the summary column plus the detail header. The individual detail
/// sections live in `SettingsTuningSections.swift`, the numeric controls in `SettingsTuningControls.swift`.
struct SettingsTuningView: View {
    @ObservedObject var viewModel: SettingsViewModel

    private let groups: [SettingsDetailGroup] = [.general, .mouse, .trackpad, .backupRestore]

    var body: some View {
        AppzSettingsSplitLayout {
            AppzSettingsSidebarList(items: groups, selection: sidebarSelection) { group in
                AppzSettingsSidebarRow(
                    title: title(for: group),
                    subtitle: value(for: group),
                    icon: icon(for: group)
                )
            }
        } detail: {
            detailHeader
            detailContent
        }
    }

    private var sidebarSelection: Binding<SettingsDetailGroup?> {
        Binding(
            get: { viewModel.selectedSettingsDetailGroup },
            set: { newValue in
                if let newValue {
                    viewModel.selectedSettingsDetailGroup = newValue
                }
            }
        )
    }

    private func title(for group: SettingsDetailGroup) -> String {
        switch group {
        case .general: "Chung"
        case .mouse: "Chuột"
        case .trackpad: "Bàn di chuột"
        case .backupRestore: "Sao lưu & Khôi phục"
        }
    }

    private func icon(for group: SettingsDetailGroup) -> String {
        switch group {
        case .general: "gearshape"
        case .mouse: "computermouse"
        case .trackpad: "hand.point.up.left"
        case .backupRestore: "arrow.triangle.2.circlepath"
        }
    }

    private func value(for group: SettingsDetailGroup) -> String {
        switch group {
        case .general:
            viewModel.config.general.launchAtLogin ? "Mở cùng macOS: Bật" : "Mở cùng macOS: Tắt"
        case .mouse:
            viewModel.config.mouseScroll.verticalScrollMode.displayName
        case .trackpad:
            "Vuốt \(viewModel.config.trackpad.tuning.rawSwipeDistancePermille) / Chạm \(viewModel.config.trackpad.tuning.tapMovementThresholdPermille)"
        case .backupRestore:
            "Cài đặt JSON"
        }
    }

    private var detailHeader: some View {
        let titleText: String
        let subtitleText: String

        switch viewModel.selectedSettingsDetailGroup {
        case .general:
            titleText = "Cài đặt chung"
            subtitleText = "Cấu hình khởi động ứng dụng và hành vi tích hợp hệ thống."
        case .mouse:
            titleText = "Cài đặt chuột"
            subtitleText = "Điều chỉnh thời gian nút và hành vi con lăn chuột."
        case .trackpad:
            titleText = "Cài đặt bàn di chuột"
            subtitleText = "Điều chỉnh hành vi chạm, giữ, vuốt và vùng đặc biệt."
        case .backupRestore:
            titleText = "Sao lưu & Khôi phục"
            subtitleText = "Sao lưu toàn bộ cấu hình ứng dụng hoặc khôi phục từ tệp JSON."
        }

        return AppzSettingsDetailHeader(title: titleText, subtitle: subtitleText)
    }

    private var detailContent: some View {
        Form {
            switch viewModel.selectedSettingsDetailGroup {
            case .general:
                generalSettings
                holdModifierSettings
            case .mouse:
                mouseSettings
            case .trackpad:
                trackpadSettings
            case .backupRestore:
                backupRestoreSettings
            }
        }
        .formStyle(.grouped)
    }

    /// Global hold-modifier option, moved out of the per-button Mouse tab so it is not mistaken
    /// for a setting of the selected button.
    private var holdModifierSettings: some View {
        Section(header: Text("Phím bổ trợ giữ")) {
            Toggle("Tất cả nút: chặn đầu vào gốc khi giữ", isOn: Binding(
                get: { viewModel.config.holdCombo.blockOriginalSecondaryInput },
                set: { newValue in
                    viewModel.mutateConfig { $0.holdCombo.blockOriginalSecondaryInput = newValue }
                }
            ))

            Text("Tuỳ chọn toàn cục: ngăn thao tác bấm hoặc cuộn gốc đến ứng dụng khi có phím bổ trợ giữ đang hoạt động.")
                .font(AppzSettingsMetrics.captionFont)
                .foregroundColor(.secondary)
        }
    }
}
