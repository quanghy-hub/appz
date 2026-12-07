import AppKit
import AppzFoundation
import SwiftUI
import TapMouseCore

// MARK: - Tuning detail sections

extension SettingsTuningView {
    // MARK: General

    var generalSettings: some View {
        Section(header: Text("Startup")) {
            Toggle("Launch TapMouse at login", isOn: Binding(
                get: { viewModel.config.general.launchAtLogin },
                set: { newValue in
                    viewModel.mutateConfig { config in
                        applyLaunchAtLoginToggle(
                            newValue: newValue,
                            config: &config,
                            controller: LaunchAtLoginManager.shared,
                            onError: { error in
                                viewModel.showInlineError("Could not update launch at login setting: \(error.localizedDescription)")
                            }
                        )
                    }
                }
            ))

            if LaunchAtLoginManager.shared.status == .requiresApproval {
                VStack(alignment: .leading, spacing: 6) {
                    Text("TapMouse requires approval in System Settings > General > Login Items to launch at login.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Button("Open System Settings...") {
                        LaunchAtLoginManager.shared.openSystemLoginItemsSettings()
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: Mouse

    @ViewBuilder
    var mouseSettings: some View {
        Section(header: Text("Button Timing")) {
            DebouncedIntField(
                title: "Hold decision delay (t1)",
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
                "Duration of press before deciding between short click and hold/combo "
                    + "(\(TuningRange.tapActionDelayMS.lowerBound)–\(TuningRange.tapActionDelayMS.upperBound) ms)."
            )
            .font(.system(size: 11))
            .foregroundColor(.secondary)

            DebouncedIntField(
                title: "Double-click window (t2)",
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
                "Increase this if you need more time between the two clicks "
                    + "(\(TuningRange.doubleClickWindowMS.lowerBound)–\(TuningRange.doubleClickWindowMS.upperBound) ms)."
            )
            .font(.system(size: 11))
            .foregroundColor(.secondary)

            DebouncedIntField(
                title: "Ignore repeat clicks within",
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

            Text("Increase this if one physical click is occasionally recognized as a double-click. 0 disables the filter.")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }

        Section(header: Text("Mouse Wheel")) {
            Toggle("Invert wheel direction", isOn: Binding(
                get: { viewModel.config.mouseScroll.invertWheelDirection },
                set: { newValue in
                    viewModel.mutateConfig { $0.mouseScroll.invertWheelDirection = newValue }
                }
            ))

            Picker("Vertical scroll translates to", selection: Binding(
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
            .accessibilityLabel("Vertical scroll translates to")

            if viewModel.config.mouseScroll.verticalScrollMode == .lineSteps {
                DebouncedIntField(
                    title: "Lines per action",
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
                    title: "Pixels per action",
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

            Picker("Horizontal scroll translates to", selection: Binding(
                get: { viewModel.config.mouseScroll.horizontalScrollMode },
                set: { newValue in
                    viewModel.mutateConfig { $0.mouseScroll.horizontalScrollMode = newValue }
                }
            )) {
                Text(MouseScrollActionMode.lineSteps.displayName).tag(MouseScrollActionMode.lineSteps)
                Text(MouseScrollActionMode.pixelSteps.displayName).tag(MouseScrollActionMode.pixelSteps)
            }
            .pickerStyle(.menu)
            .accessibilityLabel("Horizontal scroll translates to")

            DebouncedIntField(
                title: "Amount per action",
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
        Section(header: Text("Swipe Recognition")) {
            DebouncedIntField(
                title: "Swipe threshold (raw coordinate points)",
                value: Binding(
                    get: { viewModel.config.trackpad.tuning.rawSwipeDistancePermille },
                    set: { newValue in
                        viewModel.mutateConfig { $0.trackpad.tuning.rawSwipeDistancePermille = newValue }
                    }
                ),
                range: TuningRange.rawSwipeDistancePermille
            )
            DebouncedIntField(
                title: "Time allowed for swipe (ms)",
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
                title: "Touch end debounce (ms)",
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
                title: "Max stationary movement for tap",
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
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: feedback.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundColor(tint)
                .accessibilityHidden(true)

            Text(feedback.message)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss message")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(tint.opacity(0.12)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(feedback.isError ? "Error: \(feedback.message)" : "Success: \(feedback.message)")
    }
}

private struct BackupRestoreSettingsSection: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var feedback: BackupRestoreFeedback?

    var body: some View {
        Section(header: Text("Configuration File")) {
            Button("Backup Config...") {
                backupConfig()
            }
            Button("Restore Config...") {
                restoreConfig()
            }

            if let feedback {
                BackupRestoreBanner(feedback: feedback) { self.feedback = nil }
            }
        }
    }

    private func backupConfig() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "TapMouse-Backup-\(df.string(from: Date())).json"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }

            do {
                try SettingsConfigArchive.encode(viewModel.config).write(to: url, options: [.atomic])
                feedback = BackupRestoreFeedback(message: "Backup saved to \(url.lastPathComponent).", isError: false)
            } catch {
                feedback = BackupRestoreFeedback(
                    message: "Could not backup config: \(error.localizedDescription)",
                    isError: true
                )
            }
        }
    }

    private func restoreConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }

            do {
                let data = try Data(contentsOf: url)
                let loadedConfig = try SettingsConfigArchive.decode(data)

                guard confirmRestore(loadedConfig, fileName: url.lastPathComponent) else { return }

                viewModel.config = loadedConfig
                feedback = BackupRestoreFeedback(
                    message: "Configuration restored from \(url.lastPathComponent).",
                    isError: false
                )
            } catch {
                feedback = BackupRestoreFeedback(
                    message: "Could not restore config: \(error.localizedDescription)",
                    isError: true
                )
            }
        }
    }

    private func confirmRestore(_ config: AppConfig, fileName: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Restore Configuration?"
        alert.informativeText = restoreSummary(for: config, fileName: fileName)
        alert.alertStyle = SettingsConfigArchive.shellCommands(in: config).isEmpty ? .informational : .warning
        alert.addButton(withTitle: "Restore")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func restoreSummary(for config: AppConfig, fileName: String) -> String {
        let trackpadCount = config.trackpad.mappings.filter(\.isActive).count
        let buttonCount = config.buttonActions.profiles.flatMap(\.mappings).filter(\.isActive).count
        let holdCount = config.holdCombo.layers.flatMap(\.secondaryMappings).filter(\.isActive).count
        let commands = SettingsConfigArchive.shellCommands(in: config)

        var lines = [
            "Restoring \(fileName) replaces all current TapMouse settings.",
            "",
            "This backup contains:",
            "• \(trackpadCount) active trackpad gesture\(trackpadCount == 1 ? "" : "s")",
            "• \(buttonCount) button action\(buttonCount == 1 ? "" : "s")",
            "• \(holdCount) hold-modifier mapping\(holdCount == 1 ? "" : "s")",
            "• \(commands.count) shell script\(commands.count == 1 ? "" : "s")"
        ]

        if !commands.isEmpty {
            let preview = commands.prefix(3).map { "• \($0)" }.joined(separator: "\n")
            let remainingCount = commands.count - min(commands.count, 3)
            let remainder = remainingCount > 0 ? "\n… and \(remainingCount) more." : ""
            lines.append("")
            lines.append("These scripts run with your user account when their mapping is triggered:")
            lines.append(preview + remainder)
            lines.append("Restore only if you trust this file.")
        }

        return lines.joined(separator: "\n")
    }
}
