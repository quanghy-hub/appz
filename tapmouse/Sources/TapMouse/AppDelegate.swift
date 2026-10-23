import AppKit
import ApplicationServices
import AppzFoundation
import AppzPermissions
import TapMouseCore

private func appLog(_ message: String) {
    NSLog("[TapMouse] %@", message)
    fputs("[TapMouse] \(message)\n", stderr)
    TapMouseFileLog.shared.write(message)
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let configStore = ConfigStore()
    private let runtimeManager = RuntimeManager()
    private lazy var menuManager = MenuManager(target: self)
    private lazy var menuBarItemManager = MenuBarItemManager(target: self)
    private let accessibilityMonitor = AccessibilityMonitor()
    let permissionManager = PermissionManager.shared

    var settingsWindowController: SettingsWindowController?
    private var pauseMenuItems: [NSMenuItem] = []
    private var config: AppConfig = .default

    func applicationDidFinishLaunching(_: Notification) {
        ActionRunner.startTrackingFrontApp()
        logLaunchIdentity()

        permissionManager.onAccessibilityGranted = { [weak self] in
            guard let self else { return }
            runtimeManager.startEventTap(config: config)
            menuBarItemManager.updatePermissionState(isGranted: true)
        }
        permissionManager.onPermissionsChanged = { [weak self] in
            guard let self else { return }
            menuBarItemManager.updatePermissionState(isGranted: permissionManager.isAccessibilityGranted)
        }

        accessibilityMonitor.onAccessibilityTrusted = { [weak self] in
            guard let self else { return }
            runtimeManager.startEventTap(config: config)
            permissionManager.checkPermissions()
        }

        loadConfig()
        NativeTrackpadPreferenceGuard.sync(with: config.trackpad)

        let appMenuItems = menuManager.configureApplicationMenu()
        let barMenuItems = menuBarItemManager.configureMenuBar()
        pauseMenuItems = appMenuItems + barMenuItems
        menuBarItemManager.updatePausedState(isPaused: runtimeManager.isPaused, pauseMenuItems: pauseMenuItems)
        menuBarItemManager.updatePermissionState(isGranted: permissionManager.isAccessibilityGranted)

        runtimeManager.startEventTap(config: config)
        runtimeManager.startTrackpadGestures(config: config)

        if !permissionManager.isAccessibilityGranted {
            showPermissionsWindow()
        }

        accessibilityMonitor.scheduleAccessibilityStatusRechecks(isPaused: runtimeManager.isPaused)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_: Notification) {
        // The event tap can have swallowed a button-down while a drag is in
        // progress. Release those buttons before macOS tears down the app.
        runtimeManager.pause()
    }

    private func loadConfig() {
        do {
            config = try configStore.load()
        } catch {
            config = .default
            presentErrorAlert(message: error.localizedDescription)
        }
        syncLaunchAtLogin()
        runtimeManager.applyConfig(config)
    }

    private func saveConfig(_ newConfig: AppConfig) {
        let previousConfig = config
        config = newConfig

        if nativePreferenceSignature(for: previousConfig.trackpad) != nativePreferenceSignature(for: config.trackpad) {
            NativeTrackpadPreferenceGuard.sync(with: config.trackpad)
        }

        if previousConfig.general.launchAtLogin != config.general.launchAtLogin {
            syncLaunchAtLogin()
        }

        runtimeManager.applyConfig(config)
        settingsWindowController?.updateConfig(config)

        do {
            try configStore.save(config)
        } catch {
            presentErrorAlert(message: error.localizedDescription)
        }
    }

    private func syncLaunchAtLogin() {
        let desiredState = config.general.launchAtLogin
        let currentState = LaunchAtLoginManager.shared.isEnabled
        if desiredState != currentState {
            do {
                try LaunchAtLoginManager.shared.setEnabled(desiredState)
            } catch {
                appLog("Failed to sync launch at login state: \(error.localizedDescription)")
            }
        }
    }

    private func nativePreferenceSignature(for settings: TrackpadSettings) -> [TrackpadGestureID: Bool] {
        Dictionary(
            uniqueKeysWithValues: settings.mappings
                .filter { $0.gesture.nativeDefault != nil }
                .map { ($0.gesture, $0.suppressesNativeDefault) }
        )
    }

    private func logLaunchIdentity() {
        let bundle = Bundle.main
        let bundleID = bundle.bundleIdentifier ?? "missing"
        let executablePath = bundle.executableURL?.path ?? "missing"
        let bundlePath = bundle.bundleURL.path
        appLog("Launch identity: bundleIdentifier=\(bundleID), bundlePath=\(bundlePath), executablePath=\(executablePath), accessibilityTrusted=\(AXIsProcessTrusted() ? 1 : 0)")
        appLog("Launch signing: \(Self.signingSummary(for: bundle.bundleURL))")
    }

    private nonisolated static func signingSummary(for url: URL) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-dv", "--verbose=2", url.path]

        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return "codesign failed to run: \(error.localizedDescription)"
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        let interestingLines = output
            .split(separator: "\n")
            .filter { line in
                line.hasPrefix("Identifier=")
                    || line.hasPrefix("Signature=")
                    || line.hasPrefix("TeamIdentifier=")
                    || line.hasPrefix("Authority=")
            }

        if interestingLines.isEmpty {
            return output.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return interestingLines.joined(separator: ", ")
    }

    @objc func showPermissionsWindow() {
        AppzPermissionWindowController.show(coordinator: permissionManager.coordinator) { [weak self] in
            self?.runtimeManager.startEventTap(config: self?.config ?? .default)
        }
    }

    @objc func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(
                config: config,
                actionRunner: runtimeManager.actionRunner,
                trackpadGestureController: runtimeManager.trackpadGestureController,
                onChange: { [weak self] newConfig in
                    self?.saveConfig(newConfig)
                },
                onClose: { [weak self] in
                    self?.settingsWindowController = nil
                }
            )
            settingsWindowController?.window?.center()
        }

        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.center()
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func closeSettingsWindow() {
        settingsWindowController?.window?.performClose(nil)
    }

    @objc func minimizeSettingsWindow() {
        guard let window = settingsWindowForCommand() else {
            return
        }
        window.miniaturize(nil)
    }

    @objc func zoomSettingsWindow() {
        guard let window = settingsWindowForCommand() else {
            return
        }
        window.toggleFullScreen(nil)
    }

    func settingsWindowForCommand() -> NSWindow? {
        showSettings()
        guard let window = settingsWindowController?.window else {
            return nil
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return window
    }

    @objc func togglePause() {
        if runtimeManager.isPaused {
            runtimeManager.resume(config: config)
            if !AXIsProcessTrusted() {
                accessibilityMonitor.startAccessibilityRetryTimerIfNeeded(isPaused: runtimeManager.isPaused)
            }
        } else {
            runtimeManager.pause()
            accessibilityMonitor.stopAccessibilityRetryTimer()
        }
        menuBarItemManager.updatePausedState(isPaused: runtimeManager.isPaused, pauseMenuItems: pauseMenuItems)
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    private func presentErrorAlert(message: String) {
        let alert = NSAlert()
        alert.messageText = "TapMouse"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}
