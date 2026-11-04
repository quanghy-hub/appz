import AppzFoundation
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

struct SettingsTuningView: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 8) {
                    tuningSummaryCard(
                        title: "General",
                        value: viewModel.config.general.launchAtLogin ? "Launch at login: On" : "Launch at login: Off",
                        hint: "Startup and system integration",
                        group: .general
                    )
                    tuningSummaryCard(
                        title: "Mouse",
                        value: viewModel.config.mouseScroll.verticalScrollMode.displayName,
                        hint: "Buttons, wheel, scroll",
                        group: .mouse
                    )
                    tuningSummaryCard(
                        title: "Trackpad",
                        value: "Swipe \(viewModel.config.trackpad.tuning.rawSwipeDistancePermille) / Tap \(viewModel.config.trackpad.tuning.tapMovementThresholdPermille)",
                        hint: "Feel and special zones",
                        group: .trackpad
                    )
                    tuningSummaryCard(
                        title: "Backup & Restore",
                        value: "JSON settings",
                        hint: "Save or restore all settings",
                        group: .backupRestore
                    )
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

    private func tuningSummaryCard(title: String, value: String, hint: String, group: SettingsDetailGroup) -> some View {
        Button {
            viewModel.selectedSettingsDetailGroup = group
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                Text(value)
                    .font(.system(size: 12))
                    .foregroundColor(.primary)
                Text(hint)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(viewModel.selectedSettingsDetailGroup == group ? Color.accentColor.opacity(0.15) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var detailHeader: some View {
        let titleText: String
        let subtitleText: String

        switch viewModel.selectedSettingsDetailGroup {
        case .general:
            titleText = "General Settings"
            subtitleText = "Configure app startup and system integration behavior."
        case .mouse:
            titleText = "Mouse Settings"
            subtitleText = "Adjust button timing and mouse wheel behavior."
        case .trackpad:
            titleText = "Trackpad Settings"
            subtitleText = "Adjust tap, hold, swipe, and special zone behavior."
        case .backupRestore:
            titleText = "Backup & Restore"
            subtitleText = "Back up the full app configuration or restore it from a JSON file."
        }

        return VStack(alignment: .leading, spacing: 3) {
            Text(titleText)
                .font(.system(size: 21, weight: .bold))
            Text(subtitleText)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var detailContent: some View {
        Form {
            switch viewModel.selectedSettingsDetailGroup {
            case .general:
                generalSettings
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

    private var generalSettings: some View {
        Section(header: Text("Startup")) {
            Toggle("Launch TapMouse at login", isOn: Binding(
                get: { viewModel.config.general.launchAtLogin },
                set: { newValue in
                    var newConfig = viewModel.config
                    applyLaunchAtLoginToggle(
                        newValue: newValue,
                        config: &newConfig,
                        controller: LaunchAtLoginManager.shared,
                        onError: { error in
                            viewModel.showInlineError("Could not update launch at login setting: \(error.localizedDescription)")
                        }
                    )
                    viewModel.config = newConfig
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

    @ViewBuilder
    private var mouseSettings: some View {
        Section(header: Text("Button Timing")) {
            DebouncedIntField(
                title: "Hold decision delay (t1)",
                value: Binding(
                    get: { viewModel.config.holdCombo.timing.tapActionDelayMS },
                    set: { newValue in
                        var newConfig = viewModel.config
                        newConfig.holdCombo.timing.setTapActionDelayMS(newValue)
                        viewModel.config = newConfig
                    }
                ),
                range: 200 ... 800,
                step: 10,
                suffix: "ms"
            )

            Text("Duration of press before deciding between short click and hold/combo (200–800 ms).")
                .font(.system(size: 11))
                .foregroundColor(.secondary)

            DebouncedIntField(
                title: "Double-click window (t2)",
                value: Binding(
                    get: { viewModel.config.buttonActions.timing.doubleClickWindowMS },
                    set: { newValue in
                        var newConfig = viewModel.config
                        newConfig.buttonActions.timing.setDoubleClickWindowMS(newValue)
                        viewModel.config = newConfig
                    }
                ),
                range: 200 ... 800,
                step: 20,
                suffix: "ms"
            )

            Text("Increase this if you need more time between the two clicks (200–800 ms).")
                .font(.system(size: 11))
                .foregroundColor(.secondary)

            DebouncedIntField(
                title: "Ignore repeat clicks within",
                value: Binding(
                    get: { viewModel.config.buttonActions.timing.minimumDoubleClickIntervalMS },
                    set: { newValue in
                        var newConfig = viewModel.config
                        newConfig.buttonActions.timing.setMinimumDoubleClickIntervalMS(newValue)
                        viewModel.config = newConfig
                    }
                ),
                range: 0 ... max(0, viewModel.config.buttonActions.timing.doubleClickWindowMS - 40),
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
                    var newConfig = viewModel.config
                    newConfig.mouseScroll.invertWheelDirection = newValue
                    viewModel.config = newConfig
                }
            ))

            Picker("Vertical scroll translates to", selection: Binding(
                get: { viewModel.config.mouseScroll.verticalScrollMode },
                set: { newValue in
                    var newConfig = viewModel.config
                    newConfig.mouseScroll.verticalScrollMode = newValue
                    viewModel.config = newConfig
                }
            )) {
                ForEach(MouseScrollActionMode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.menu)

            if viewModel.config.mouseScroll.verticalScrollMode == .lineSteps {
                DebouncedIntField(
                    title: "Lines per action",
                    value: Binding(
                        get: { viewModel.config.mouseScroll.verticalScrollLines },
                        set: { newValue in
                            var newConfig = viewModel.config
                            newConfig.mouseScroll.verticalScrollLines = newValue
                            viewModel.config = newConfig
                        }
                    ),
                    range: 1 ... 200,
                    step: 1
                )
            }
            if viewModel.config.mouseScroll.verticalScrollMode == .pixelSteps {
                DebouncedIntField(
                    title: "Pixels per action",
                    value: Binding(
                        get: { viewModel.config.mouseScroll.verticalScrollPixels },
                        set: { newValue in
                            var newConfig = viewModel.config
                            newConfig.mouseScroll.verticalScrollPixels = newValue
                            viewModel.config = newConfig
                        }
                    ),
                    range: 1 ... 200,
                    step: 5,
                    suffix: "px"
                )
            }

            Picker("Horizontal scroll translates to", selection: Binding(
                get: { viewModel.config.mouseScroll.horizontalScrollMode },
                set: { newValue in
                    var newConfig = viewModel.config
                    newConfig.mouseScroll.horizontalScrollMode = newValue
                    viewModel.config = newConfig
                }
            )) {
                Text(MouseScrollActionMode.lineSteps.displayName).tag(MouseScrollActionMode.lineSteps)
                Text(MouseScrollActionMode.pixelSteps.displayName).tag(MouseScrollActionMode.pixelSteps)
            }
            .pickerStyle(.menu)

            DebouncedIntField(
                title: "Amount per action",
                value: Binding(
                    get: { viewModel.config.mouseScroll.horizontalActionPixels },
                    set: { newValue in
                        var newConfig = viewModel.config
                        newConfig.mouseScroll.horizontalActionPixels = newValue
                        viewModel.config = newConfig
                    }
                ),
                range: 1 ... 200,
                step: 5,
                suffix: "px"
            )
        }
    }

    private var trackpadSettings: some View {
        Section(header: Text("Swipe Recognition")) {
            tuningField(title: "Swipe threshold (raw coordinate points)", value: Binding(
                get: { viewModel.config.trackpad.tuning.rawSwipeDistancePermille },
                set: { var c = viewModel.config; c.trackpad.tuning.rawSwipeDistancePermille = $0; viewModel.config = c }
            ), range: 1 ... 100)
            tuningField(title: "Time allowed for swipe (ms)", value: Binding(
                get: { viewModel.config.trackpad.tuning.rawSwipeOneShotWindowMS },
                set: { var c = viewModel.config; c.trackpad.tuning.rawSwipeOneShotWindowMS = $0; viewModel.config = c }
            ), range: 50 ... 1000, suffix: "ms")
            tuningField(title: "Touch end debounce (ms)", value: Binding(
                get: { viewModel.config.trackpad.tuning.touchEndDebounceMS },
                set: { var c = viewModel.config; c.trackpad.tuning.touchEndDebounceMS = $0; viewModel.config = c }
            ), range: 20 ... 240, suffix: "ms")
            tuningField(title: "Max stationary movement for tap", value: Binding(
                get: { viewModel.config.trackpad.tuning.tapMovementThresholdPermille },
                set: { var c = viewModel.config; c.trackpad.tuning.tapMovementThresholdPermille = $0; viewModel.config = c }
            ), range: 1 ... 50)
        }
    }

    private func tuningField(title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int = 1, suffix: String? = nil) -> some View {
        DebouncedIntField(title: title, value: value, range: range, step: step, suffix: suffix)
    }

    private var backupRestoreSettings: some View {
        Section {
            Button("Backup Config...") {
                backupConfig()
            }
            Button("Restore Config...") {
                restoreConfig()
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
            } catch {
                viewModel.showInlineError("Could not backup config: \(error.localizedDescription)")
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

                let commands = SettingsConfigArchive.shellCommands(in: loadedConfig)
                if !commands.isEmpty {
                    let preview = commands.prefix(3).map { "• \($0)" }.joined(separator: "\n")
                    let remainingCount = commands.count - min(commands.count, 3)
                    let remainder = remainingCount > 0 ? "\n… and \(remainingCount) more." : ""
                    let alert = NSAlert()
                    alert.messageText = "Restored configuration contains shell scripts"
                    alert.informativeText = "These scripts run with your user account when their mapping is triggered:\n\n\(preview)\(remainder)\n\nRestore only if you trust this file."
                    alert.alertStyle = .warning
                    alert.addButton(withTitle: "Restore")
                    alert.addButton(withTitle: "Cancel")
                    if alert.runModal() != .alertFirstButtonReturn {
                        return
                    }
                }

                viewModel.config = loadedConfig
            } catch {
                viewModel.showInlineError("Could not restore config: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - Number Input Field

func parseAndClampDebouncedInt(text: String, range: ClosedRange<Int>, fallback: Int) -> Int {
    if let num = Int(text.filter(\.isNumber)) {
        min(max(num, range.lowerBound), range.upperBound)
    } else {
        fallback
    }
}

func shouldCommitDebouncedFieldOnDisappear(hasPendingWorkItem: Bool) -> Bool {
    hasPendingWorkItem
}

struct DebouncedIntField: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 1
    var suffix: String?

    @State private var text: String = ""
    @FocusState private var isFocused: Bool
    @State private var debounceWorkItem: DispatchWorkItem?

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(title)
            Spacer()
            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 58)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .onSubmit {
                    commitValue()
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused {
                        commitValue()
                    }
                }
                .onChange(of: text) {
                    guard isFocused else { return }
                    debounceWorkItem?.cancel()
                    let item = DispatchWorkItem {
                        commitValue()
                    }
                    debounceWorkItem = item
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: item)
                }
            if let suffix {
                Text(suffix)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .frame(width: 20, alignment: .leading)
            }
            Stepper("", value: Binding(
                get: { value },
                set: { newVal in
                    debounceWorkItem?.cancel()
                    value = newVal
                    text = "\(newVal)"
                }
            ), in: range, step: step)
                .labelsHidden()
        }
        .onAppear {
            text = "\(value)"
        }
        .onDisappear {
            if shouldCommitDebouncedFieldOnDisappear(hasPendingWorkItem: debounceWorkItem != nil) {
                commitValue()
            } else {
                debounceWorkItem?.cancel()
            }
        }
        .onChange(of: value) { _, newValue in
            if !isFocused {
                text = "\(newValue)"
            }
        }
    }

    private func commitValue() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        let clamped = parseAndClampDebouncedInt(text: text, range: range, fallback: value)
        if value != clamped {
            value = clamped
        }
        text = "\(clamped)"
    }
}
