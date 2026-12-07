import AppzUI
import SwiftUI
import TapMouseCore

// MARK: - Capture mode picker

/// Quyết định hiển thị cho control capture mode.
///
/// Runtime hiện chỉ hỗ trợ một mode (`TrackpadCaptureMode.allCases == [.privateRawTouch]`), nên một
/// `Picker` một lựa chọn chỉ là dead UI: khi chỉ có <= 1 mode hỗ trợ, control được render thành label
/// read-only; menu chỉ xuất hiện khi thật sự có lựa chọn để chọn.
struct TrackpadCaptureModePresentation: Equatable {
    let supportedModes: [TrackpadCaptureMode]
    let selectedMode: TrackpadCaptureMode

    init(selectedMode: TrackpadCaptureMode, supportedModes: [TrackpadCaptureMode] = TrackpadCaptureMode.allCases) {
        var unique: [TrackpadCaptureMode] = []
        for mode in supportedModes where !unique.contains(mode) {
            unique.append(mode)
        }
        if unique.isEmpty {
            unique = [selectedMode]
        }
        self.supportedModes = unique
        self.selectedMode = unique.contains(selectedMode) ? selectedMode : unique[0]
    }

    /// Chỉ render `Picker` khi có nhiều hơn một mode; nếu không thì render label read-only.
    var showsPicker: Bool {
        supportedModes.count > 1
    }

    var pickerOptions: [TrackpadCaptureMode] {
        supportedModes
    }

    var readOnlyValue: String {
        selectedMode.displayName
    }

    var readOnlyLabel: String {
        "Chế độ bắt cử chỉ: \(selectedMode.displayName)"
    }

    var accessibilityIdentifier: String {
        showsPicker ? "trackpad-capture-mode-picker" : "trackpad-capture-mode-label"
    }
}

/// Capture-mode selector shared by the trackpad and edge-zone screens.
/// Writes through `SettingsViewModel.setCaptureMode`, i.e. the same coalesced config path as every
/// other setting.
struct TrackpadCaptureModePicker: View {
    @ObservedObject var viewModel: SettingsViewModel

    private var presentation: TrackpadCaptureModePresentation {
        TrackpadCaptureModePresentation(selectedMode: viewModel.config.trackpad.captureMode)
    }

    var body: some View {
        if presentation.showsPicker {
            Picker("Chế độ bắt cử chỉ", selection: Binding(
                get: { viewModel.config.trackpad.captureMode },
                set: { viewModel.setCaptureMode($0) }
            )) {
                ForEach(presentation.pickerOptions) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel("Chế độ bắt cử chỉ")
            .accessibilityValue(presentation.selectedMode.displayName)
            .accessibilityIdentifier(presentation.accessibilityIdentifier)
        } else {
            HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                Text("Chế độ bắt cử chỉ")
                    .font(AppzSettingsMetrics.subtitleFont)
                    .foregroundColor(.secondary)
                Text(presentation.readOnlyValue)
                    .font(AppzSettingsMetrics.subtitleFont.weight(.semibold))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Chế độ bắt cử chỉ")
            .accessibilityValue(presentation.readOnlyValue)
            .accessibilityIdentifier(presentation.accessibilityIdentifier)
        }
    }
}
