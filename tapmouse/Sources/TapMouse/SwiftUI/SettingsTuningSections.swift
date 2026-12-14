import AppKit
import AppzFoundation
import AppzUI
import SwiftUI
import TapMouseCore

// MARK: - Tuning detail sections

extension SettingsTuningView {
    // MARK: General

    var generalSettings: some View {
        Section(header: Text("Khởi động")) {
            Toggle("Mở TapMouse cùng macOS", isOn: Binding(
                get: { viewModel.config.general.launchAtLogin },
                set: { newValue in
                    viewModel.mutateConfig { config in
                        applyLaunchAtLoginToggle(
                            newValue: newValue,
                            config: &config,
                            controller: LaunchAtLoginManager.shared,
                            onError: { error in
                                viewModel.presentInlineError("Không thể cập nhật cài đặt mở cùng macOS: \(error.localizedDescription)")
                            }
                        )
                    }
                }
            ))

            if LaunchAtLoginManager.shared.status == .requiresApproval {
                VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                    Text("TapMouse cần được chấp thuận trong Cài đặt hệ thống > Chung > Mục đăng nhập để mở cùng macOS.")
                        .font(AppzSettingsMetrics.captionFont)
                        .foregroundColor(.secondary)
                    Button("Mở Cài đặt hệ thống...") {
                        LaunchAtLoginManager.shared.openSystemLoginItemsSettings()
                    }
                }
                .padding(.vertical, AppzSettingsMetrics.rowSpacing)
            }
        }
    }

    // MARK: Mouse

    @ViewBuilder
    var mouseSettings: some View {
        Section(header: Text("Thời gian nút")) {
            DebouncedIntField(
                title: "Độ trễ quyết định giữ (t1)",
                value: Binding(
                    get: { viewModel.config.holdCombo.timing.tapActionDelayMS },
                    set: { newValue in
                        viewModel.mutateConfig { $0.holdCombo.timing.setTapActionDelayMS(newValue) }
                    }
                ),
                range: TuningRange.tapActionDelayMS,
                step: 10,
                suffix: "ms"
            )

            Text(
                "Thời gian nhấn trước khi quyết định giữa bấm ngắn và giữ/tổ hợp "
                    + "(\(TuningRange.tapActionDelayMS.lowerBound)–\(TuningRange.tapActionDelayMS.upperBound) ms)."
            )
            .font(AppzSettingsMetrics.captionFont)
            .foregroundColor(.secondary)

            DebouncedIntField(
                title: "Khoảng thời gian bấm đúp (t2)",
                value: Binding(
                    get: { viewModel.config.buttonActions.timing.doubleClickWindowMS },
                    set: { newValue in
                        viewModel.mutateConfig { $0.buttonActions.timing.setDoubleClickWindowMS(newValue) }
                    }
                ),
                range: TuningRange.doubleClickWindowMS,
                step: 20,
                suffix: "ms"
            )

            Text(
                "Tăng giá trị này nếu bạn cần nhiều thời gian hơn giữa hai lần bấm "
                    + "(\(TuningRange.doubleClickWindowMS.lowerBound)–\(TuningRange.doubleClickWindowMS.upperBound) ms)."
            )
            .font(AppzSettingsMetrics.captionFont)
            .foregroundColor(.secondary)

            DebouncedIntField(
                title: "Bỏ qua lần bấm lặp trong khoảng",
                value: Binding(
                    get: { viewModel.config.buttonActions.timing.minimumDoubleClickIntervalMS },
                    set: { newValue in
                        viewModel.mutateConfig { $0.buttonActions.timing.setMinimumDoubleClickIntervalMS(newValue) }
                    }
                ),
                range: TuningRange.minimumDoubleClickIntervalMS(
                    doubleClickWindowMS: viewModel.config.buttonActions.timing.doubleClickWindowMS
                ),
                step: 5,
                suffix: "ms"
            )

            Text("Tăng giá trị này nếu một lần bấm vật lý đôi khi bị nhận thành bấm đúp. 0 sẽ tắt bộ lọc.")
                .font(AppzSettingsMetrics.captionFont)
                .foregroundColor(.secondary)
        }

        Section(header: Text("Con lăn chuột")) {
            Toggle("Đảo chiều con lăn", isOn: Binding(
                get: { viewModel.config.mouseScroll.invertWheelDirection },
                set: { newValue in
                    viewModel.mutateConfig { $0.mouseScroll.invertWheelDirection = newValue }
                }
            ))

            Picker("Cuộn dọc chuyển thành", selection: Binding(
                get: { viewModel.config.mouseScroll.verticalScrollMode },
                set: { newValue in
                    viewModel.mutateConfig { $0.mouseScroll.verticalScrollMode = newValue }
                }
            )) {
                ForEach(MouseScrollActionMode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .accessibilityLabel("Cuộn dọc chuyển thành")

            if viewModel.config.mouseScroll.verticalScrollMode == .lineSteps {
                DebouncedIntField(
                    title: "Số dòng mỗi hành động",
                    value: Binding(
                        get: { viewModel.config.mouseScroll.verticalScrollLines },
                        set: { newValue in
                            viewModel.mutateConfig { $0.mouseScroll.verticalScrollLines = newValue }
                        }
                    ),
                    range: TuningRange.scrollLineCount,
                    step: 1
                )
            }
            if viewModel.config.mouseScroll.verticalScrollMode == .pixelSteps {
                DebouncedIntField(
                    title: "Số điểm ảnh mỗi hành động",
                    value: Binding(
                        get: { viewModel.config.mouseScroll.verticalScrollPixels },
                        set: { newValue in
                            viewModel.mutateConfig { $0.mouseScroll.verticalScrollPixels = newValue }
                        }
                    ),
                    range: TuningRange.scrollPixelCount,
                    step: 5,
                    suffix: "px"
                )
            }

            Picker("Cuộn ngang chuyển thành", selection: Binding(
                get: { viewModel.config.mouseScroll.horizontalScrollMode },
                set: { newValue in
                    viewModel.mutateConfig { $0.mouseScroll.horizontalScrollMode = newValue }
                }
            )) {
                Text(MouseScrollActionMode.lineSteps.displayName).tag(MouseScrollActionMode.lineSteps)
                Text(MouseScrollActionMode.pixelSteps.displayName).tag(MouseScrollActionMode.pixelSteps)
            }
            .pickerStyle(.menu)
            .accessibilityLabel("Cuộn ngang chuyển thành")

            DebouncedIntField(
                title: "Số lượng mỗi hành động",
                value: Binding(
                    get: { viewModel.config.mouseScroll.horizontalActionPixels },
                    set: { newValue in
                        viewModel.mutateConfig { $0.mouseScroll.horizontalActionPixels = newValue }
                    }
                ),
                range: TuningRange.scrollPixelCount,
                step: 5,
                suffix: "px"
            )
        }
    }

    // MARK: Trackpad

    var trackpadSettings: some View {
        Section(header: Text("Nhận diện vuốt")) {
            DebouncedIntField(
                title: "Ngưỡng vuốt (điểm toạ độ thô)",
                value: Binding(
                    get: { viewModel.config.trackpad.tuning.rawSwipeDistancePermille },
                    set: { newValue in
                        viewModel.mutateConfig { $0.trackpad.tuning.rawSwipeDistancePermille = newValue }
                    }
                ),
                range: TuningRange.rawSwipeDistancePermille
            )
            DebouncedIntField(
                title: "Thời gian cho phép vuốt (ms)",
                value: Binding(
                    get: { viewModel.config.trackpad.tuning.rawSwipeOneShotWindowMS },
                    set: { newValue in
                        viewModel.mutateConfig { $0.trackpad.tuning.rawSwipeOneShotWindowMS = newValue }
                    }
                ),
                range: TuningRange.rawSwipeOneShotWindowMS,
                suffix: "ms"
            )
            DebouncedIntField(
                title: "Chống dội khi kết thúc chạm (ms)",
                value: Binding(
                    get: { viewModel.config.trackpad.tuning.touchEndDebounceMS },
                    set: { newValue in
                        viewModel.mutateConfig { $0.trackpad.tuning.touchEndDebounceMS = newValue }
                    }
                ),
                range: TuningRange.touchEndDebounceMS,
                suffix: "ms"
            )
            DebouncedIntField(
                title: "Chuyển động tĩnh tối đa cho chạm",
                value: Binding(
                    get: { viewModel.config.trackpad.tuning.tapMovementThresholdPermille },
                    set: { newValue in
                        viewModel.mutateConfig { $0.trackpad.tuning.tapMovementThresholdPermille = newValue }
                    }
                ),
                range: TuningRange.tapMovementThresholdPermille
            )
        }
    }

    // MARK: Backup & Restore

    var backupRestoreSettings: some View {
        BackupRestoreSettingsSection(viewModel: viewModel)
    }
}

// MARK: - Backup & Restore section

private struct BackupRestoreFeedback: Equatable {
    let message: String
    let isError: Bool
}

private struct BackupRestoreBanner: View {
    let feedback: BackupRestoreFeedback
    let onDismiss: () -> Void

    private var tint: Color {
        feedback.isError ? .orange : .green
    }

    var body: some View {
        HStack(alignment: .top, spacing: AppzSettingsMetrics.rowSpacing) {
            Image(systemName: feedback.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundColor(tint)
                .accessibilityHidden(true)

            Text(feedback.message)
                .font(AppzSettingsMetrics.captionFont)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: AppzSettingsMetrics.rowSpacing)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(AppzSettingsMetrics.captionFont.weight(.semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bỏ qua thông báo")
        }
        .padding(AppzSettingsMetrics.rowSpacing)
        .background(RoundedRectangle(cornerRadius: AppzSettingsMetrics.cardCornerRadius).fill(tint.opacity(0.12)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(feedback.isError ? "Lỗi: \(feedback.message)" : "Thành công: \(feedback.message)")
    }
}

private struct BackupRestoreSettingsSection: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var feedback: BackupRestoreFeedback?

    var body: some View {
        Section(header: Text("Tệp cấu hình")) {
            Button("Sao lưu cấu hình...") {
                backupConfig()
            }
            Button("Khôi phục cấu hình...") {
                restoreConfig()
            }

            if let feedback {
                BackupRestoreBanner(feedback: feedback) { self.feedback = nil }
            }
        }
    }

    private func backupConfig() {
        SettingsBackupService.saveBackup(config: viewModel.config) { result in
            switch result {
            case let .saved(fileName):
                feedback = BackupRestoreFeedback(message: "Đã lưu bản sao lưu vào \(fileName).", isError: false)
            case let .failed(message):
                feedback = BackupRestoreFeedback(
                    message: "Không thể sao lưu cấu hình: \(message)",
                    isError: true
                )
            case .cancelled:
                break
            }
        }
    }

    private func restoreConfig() {
        SettingsBackupService.loadRestoreConfig { result in
            switch result {
            case let .restored(config, fileName):
                viewModel.config = config
                feedback = BackupRestoreFeedback(
                    message: "Đã khôi phục cấu hình từ \(fileName).",
                    isError: false
                )
            case let .failed(message):
                feedback = BackupRestoreFeedback(
                    message: "Không thể khôi phục cấu hình: \(message)",
                    isError: true
                )
            case .cancelled:
                break
            }
        }
    }
}
