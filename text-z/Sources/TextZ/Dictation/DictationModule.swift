import AppKit
import AppzHotKey
import Combine
import Foundation

/// Opt-in dictation module owned by `AppDelegate`.
///
/// Stays completely inert while `preferences.enabled` is false (the default):
/// no shortcut monitor, no microphone/speech permission prompts. The monitor
/// is owned here — not by TextZ's global hotkey system — so hold-to-talk
/// (`TriggerMode.hold`) keeps working.
@MainActor
final class DictationModule {
    let preferences: DictationPreferences
    let permissions: DictationPermissions

    /// Mirrors Dictation-Z AppDelegate's controller construction.
    private lazy var controller = DictationController(
        preferences: preferences,
        recorder: AudioRecorder(),
        overlay: OverlayController(),
        textInserter: LiveTextInserter(),
        engineFactory: { [weak self] kind in
            guard let self else { return nil }
            return DefaultEngineFactory.makeEngine(
                kind,
                geminiModel: preferences.geminiModel,
                language: preferences.dictationLanguage
            )
        },
        hasKey: KeychainStore.hasKey,
        microphoneAuthorization: AudioRecorder.microphoneAuthorization,
        requestMicrophonePermission: AudioRecorder.requestMicrophonePermission,
        openMicrophoneSettings: { [weak self] in self?.permissions.openMicrophoneSettings() }
    )

    /// Forwards dictation state changes (e.g. text-field pill recording indicator).
    func sinkState(_ receive: @escaping (DictationController.State) -> Void) -> AnyCancellable {
        controller.$state
            .receive(on: DispatchQueue.main)
            .sink(receiveValue: receive)
    }

    /// Created lazily by `start()` only when dictation is enabled.
    private var monitor: AppzShortcutMonitor?
    /// Tracks whether the current key press began a hold-to-talk session so
    /// switching `triggerMode` mid-hold still releases cleanly.
    private var activeHold = false
    private var cancellables = Set<AnyCancellable>()

    init(
        preferences: DictationPreferences = .shared,
        permissions: DictationPermissions = .shared
    ) {
        self.preferences = preferences
        self.permissions = permissions
        bindPreferences()
    }

    /// Starts the shortcut monitor when enabled; a no-op when disabled.
    /// Never prompts for microphone/speech/accessibility permissions.
    func start() {
        KeychainStore.migrateLegacyKeys()
        guard preferences.enabled else { return }
        startMonitor()
    }

    /// Menu-bar entry point: enabling dictation starts the monitor first,
    /// then toggles recording. When already enabled, just toggles.
    func toggle() {
        if !preferences.enabled {
            preferences.enabled = true
            start()
        }
        controller.toggle()
    }

    /// Stops the monitor and cancels any active recording. Safe to call
    /// when dictation was never enabled (nothing was created).
    func shutdown() {
        stopMonitorAndCancel()
    }

    // MARK: - Monitor lifecycle

    private func startMonitor() {
        guard preferences.enabled else { return }
        if monitor == nil {
            let monitor = AppzShortcutMonitor(log: { DebugLog.write($0) })
            configureMonitor(monitor)
            self.monitor = monitor
        }
        monitor?.update(shortcut: preferences.hotkey)
        monitor?.start()
        DebugLog.write("dictation monitor started monitoring=\(monitor?.isMonitoring ?? false)")
    }

    private func stopMonitorAndCancel() {
        guard let monitor else { return }
        // Cancel the active recording before tearing down the event tap so
        // the microphone is released immediately (mirrors Dictation-Z).
        activeHold = false
        controller.cancel()
        monitor.stop()
    }

    /// Wires the shortcut monitor callbacks to the controller, mirroring
    /// Dictation-Z's `configureMonitor()` (tap/press/release/cancel/chord).
    /// The Dictation-Z settings-window start-suppression is not ported:
    /// TextZ's settings window is not the dictation settings delegate.
    private func configureMonitor(_ monitor: AppzShortcutMonitor) {
        monitor.onTap = { [weak self] in
            guard let self, preferences.triggerMode == .toggle else { return }
            controller.toggle()
        }
        monitor.onPress = { [weak self] in
            guard let self, preferences.triggerMode == .hold else { return }
            activeHold = true
            controller.begin()
        }
        // Only the start branch is ever suppressed in Dictation-Z; the stop
        // branch always goes through so a recording never hangs.
        monitor.onRelease = { [weak self] in
            guard let self, activeHold || preferences.triggerMode == .hold else { return }
            activeHold = false
            controller.end()
        }
        monitor.onCancel = { [weak self] in
            guard let self else { return }
            activeHold = false
            controller.cancel()
        }
        monitor.isBusy = { [weak self] in
            guard let self else { return false }
            return controller.state != .idle
        }
        // Holding the shortcut and pressing another key (⌥+Delete) is a chord,
        // not hold-to-talk: cancel the just-started recording.
        monitor.onChord = { [weak self] in
            guard let self, activeHold || preferences.triggerMode == .hold else { return }
            activeHold = false
            controller.cancel()
        }
    }

    /// Observes preference changes for the module's whole lifetime, installed
    /// in `init` (not `start()`) so flipping `enabled` in Settings starts or
    /// stops the monitor even when the module launched disabled.
    private func bindPreferences() {
        preferences.$enabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                Task { @MainActor in
                    guard let self else { return }
                    if enabled {
                        self.startMonitor()
                    } else {
                        self.stopMonitorAndCancel()
                    }
                }
            }
            .store(in: &cancellables)

        preferences.$hotkey
            .receive(on: DispatchQueue.main)
            .sink { [weak self] shortcut in
                Task { @MainActor in
                    guard let self, self.preferences.enabled else { return }
                    self.monitor?.update(shortcut: shortcut)
                }
            }
            .store(in: &cancellables)

        // Khi user cấp quyền Accessibility sau lúc mở app, tự nâng tap `.localMonitorOnly` lên system tap.
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self,
                          self.preferences.enabled,
                          AppzShortcutMonitor.accessibilityGranted(),
                          !(self.monitor?.isMonitoring ?? false)
                    else { return }
                    self.startMonitor()
                }
            }
            .store(in: &cancellables)
    }
}
