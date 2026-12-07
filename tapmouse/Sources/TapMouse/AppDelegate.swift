import AppKit
import ApplicationServices
import AppzFoundation
import AppzPermissions
import AppzUI
import TapMouseCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let configStore = ConfigStore()
    private lazy var runtimeManager = RuntimeManager(
        preferenceGuardRestore: {
            // Quit/pause path: không bao giờ block main thread; restore chạy trên queue riêng
            // của guard (idempotent — gọi nhiều lần cũng chỉ restore một lần).
            NativeTrackpadPreferenceGuard.restoreAll(timeout: 0)
        }
    )
    private lazy var menuManager = MenuManager(target: self)
    private lazy var menuBarItemManager = MenuBarItemManager(target: self)
    let permissionManager = PermissionManager.shared

    var settingsWindowController: SettingsWindowController?
    private var pauseMenuItems: [NSMenuItem] = []
    private var config: AppConfig = .default

    func applicationDidFinishLaunching(_: Notification) {
        ActionRunner.startTrackingFrontApp()
        logLaunchIdentity()

        // Coordinator kiểm tra quyền định kỳ tới khi được cấp (cả sau khi đóng cửa sổ quyền) rồi gọi callback này.
        permissionManager.onAccessibilityGranted = { [weak self] in
            guard let self else { return }
            tapMouseLog("Accessibility granted: starting event tap")
            runtimeManager.startEventTap(config: config)
            menuBarItemManager.updatePermissionState(isGranted: true)
        }
        permissionManager.onPermissionsChanged = { [weak self] in
            guard let self else { return }
            menuBarItemManager.updatePermissionState(isGranted: permissionManager.isAccessibilityGranted)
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
        // Restore chạy trên preferenceQueue của guard. KHÔNG chờ bằng semaphore trên main thread
        // ở quit path (trước đây chờ tới 3s, và gọi restore lần thứ hai).
        NativeTrackpadPreferenceGuard.restoreAll(timeout: 0)
        tapMouseLog("Native gesture restore dispatched on quit (non-blocking)")
    }

    private func loadConfig() {
        do {
            config = try configStore.load()
            logConfigLoadReport()
        } catch {
            config = .default
            presentErrorAlert(message: error.localizedDescription)
        }
        syncLaunchAtLogin()
        runtimeManager.applyConfig(config)
    }

    /// Config decode "khoan dung": phần bỏ được vẫn nạp (không mất cả file) nhưng phải được log lại
    /// — `load()` không được coi là thành công trọn vẹn khi có mapping bị bỏ.
    private func logConfigLoadReport() {
        let report = configStore.lastLoadReport
        guard !report.isClean else { return }
        tapMouseLog("Config loaded with \(report.droppedCount) dropped/invalid setting(s): \(report.summary)")
    }

    private func saveConfig(_ newConfig: AppConfig) {
        let previousConfig = config
        config = newConfig

        if AppDelegateHelpers.shouldSyncNativePreferences(
            previous: previousConfig.trackpad,
            new: config.trackpad,
            isPaused: runtimeManager.isPaused
        ) {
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
                tapMouseLog("Failed to sync launch at login state: \(error.localizedDescription)")
            }
        }
    }

    private func nativePreferenceSignature(for settings: TrackpadSettings) -> [TrackpadGestureID: Bool] {
        AppDelegateHelpers.nativePreferenceSignature(for: settings)
    }

    private func logLaunchIdentity() {
        let bundle = Bundle.main
        let bundleID = bundle.bundleIdentifier ?? "missing"
        let executablePath = bundle.executableURL?.path ?? "missing"
        let bundlePath = bundle.bundleURL.path
        let isTrusted = MacPermissionType.accessibility.isGranted
        let bundleURL = bundle.bundleURL

        DispatchQueue.global(qos: .utility).async {
            tapMouseLog(
                "Launch identity: bundleIdentifier=\(bundleID), bundlePath=\(bundlePath), executablePath=\(executablePath), accessibilityTrusted=\(isTrusted ? 1 : 0)"
            )
            tapMouseLog("Launch signing: \(Self.signingSummary(for: bundleURL))")
        }
    }

    private nonisolated static func signingSummary(
        for url: URL,
        processRunner: ProcessRunning = SystemProcessRunner.shared
    ) -> String {
        let result = processRunner.run(
            executable: "/usr/bin/codesign",
            arguments: ["-dv", "--verbose=2", url.path],
            timeout: 3.0
        )

        let output = result.stderr.isEmpty ? result.stdout : result.stderr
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

        if let window = settingsWindowController?.window,
           AppDelegateHelpers.shouldDeminiaturizeSettingsWindow(isMiniaturized: window.isMiniaturized)
        {
            window.deminiaturize(nil)
        }

        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func closeSettingsWindow() {
        settingsWindowController?.window?.performClose(nil)
    }

    @objc func minimizeSettingsWindow() {
        guard let window = settingsWindowController?.window,
              AppDelegateHelpers.canMinimizeSettingsWindow(isVisible: window.isVisible, isMiniaturized: window.isMiniaturized)
        else {
            return
        }
        window.miniaturize(nil)
    }

    @objc func zoomSettingsWindow() {
        guard let window = settingsWindowController?.window,
              AppDelegateHelpers.canZoomSettingsWindow(isVisible: window.isVisible, isMiniaturized: window.isMiniaturized)
        else {
            return
        }
        window.zoom(nil)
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
            if !MacPermissionType.accessibility.isGranted {
                // Quyền bị thu hồi lúc tạm dừng: coordinator đã ngừng theo dõi (từng đủ quyền) nên bật lại để tự chạy
                // event tap khi được cấp.
                permissionManager.checkPermissions()
                permissionManager.startMonitoring()
            }
        } else {
            runtimeManager.pause()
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

enum AppDelegateHelpers {
    static let defaultMinimumSettingsSize = NSSize(
        width: AppzPanelMetrics.standardSettingsMinWidth,
        height: AppzPanelMetrics.standardSettingsMinHeight
    )

    static var guardedGestures: Set<TrackpadGestureID> {
        NativeTrackpadPreferenceGuard.guardedGestures
    }

    static func shouldDeminiaturizeSettingsWindow(isMiniaturized: Bool) -> Bool {
        isMiniaturized
    }

    static func canMinimizeSettingsWindow(isVisible: Bool, isMiniaturized: Bool) -> Bool {
        isVisible && !isMiniaturized
    }

    static func canZoomSettingsWindow(isVisible: Bool, isMiniaturized: Bool = false) -> Bool {
        isVisible && !isMiniaturized
    }

    static func nativePreferenceSignature(
        for settings: TrackpadSettings,
        guardedGestures: Set<TrackpadGestureID> = Self.guardedGestures
    ) -> [TrackpadGestureID: Bool] {
        Dictionary(
            settings.mappings
                .filter { guardedGestures.contains($0.gesture) }
                .map { ($0.gesture, $0.suppressesNativeDefault) },
            uniquingKeysWith: { _, last in last }
        )
    }

    /// Những gì thực sự quyết định việc ghi preference hệ thống: cờ runtime + capture mode + mapping
    /// của các gesture được guard. Trước đây chỉ so mapping nên bật/tắt `runtimeEnabled` (hoặc đổi
    /// `captureMode`) không được coi là thay đổi → system prefs bị lệch trạng thái.
    struct NativePreferenceState: Equatable {
        var runtimeEnabled: Bool
        var captureMode: TrackpadCaptureMode
        var suppressedGestures: [TrackpadGestureID: Bool]
    }

    static func nativePreferenceState(
        for settings: TrackpadSettings,
        guardedGestures: Set<TrackpadGestureID> = Self.guardedGestures
    ) -> NativePreferenceState {
        NativePreferenceState(
            runtimeEnabled: settings.runtimeEnabled,
            captureMode: settings.captureMode,
            suppressedGestures: nativePreferenceSignature(for: settings, guardedGestures: guardedGestures)
        )
    }

    static func shouldSyncNativePreferences(
        previous: TrackpadSettings,
        new: TrackpadSettings,
        isPaused: Bool,
        guardedGestures: Set<TrackpadGestureID> = Self.guardedGestures
    ) -> Bool {
        guard !isPaused else { return false }
        return nativePreferenceState(for: previous, guardedGestures: guardedGestures)
            != nativePreferenceState(for: new, guardedGestures: guardedGestures)
    }

    static func resizedSettingsFrame(
        current: NSRect,
        screen: NSRect,
        scale: CGFloat,
        minimumSize: NSSize = defaultMinimumSettingsSize
    ) -> NSRect {
        let effectiveMinSize = (minimumSize.width > 0 && minimumSize.height > 0)
            ? minimumSize
            : defaultMinimumSettingsSize
        let width = min(max(current.width * scale, effectiveMinSize.width), screen.width)
        let height = min(max(current.height * scale, effectiveMinSize.height), screen.height)
        return NSRect(
            x: current.midX - width / 2,
            y: current.midY - height / 2,
            width: width,
            height: height
        ).clampedToSettingsScreen(screen)
    }
}
