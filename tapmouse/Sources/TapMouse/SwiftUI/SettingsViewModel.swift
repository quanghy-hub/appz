import AppKit
import Combine
import SwiftUI
import TapMouseCore

@MainActor
final class SettingsViewModel: ObservableObject {
    /// Default window during which consecutive edits are coalesced into a single `onChange` (persist + runtime apply).
    static let defaultConfigFlushDelay = Duration.milliseconds(250)

    @Published var config: AppConfig {
        didSet {
            guard !isCommittingLocalChange else { return }
            scheduleConfigFlush()
        }
    }

    @Published var selectedSection: SettingsSection = .mouse
    @Published var selectedSettingsDetailGroup: SettingsDetailGroup = .mouse
    @Published var selectedPrimaryButton: MouseButton = .button3
    @Published var selectedFingerCount: TrackpadFingerCount = .two
    @Published var selectedSpecialPosition: TrackpadGestureKind = .leftEdgeForceTop
    /// Last non-blocking error shown as a banner in the settings window.
    @Published var inlineErrorMessage: String?

    let actionRunner: ActionRunner
    private let trackpadGestureControllerProvider: (() -> TrackpadGestureController?)?
    private weak var directTrackpadGestureController: TrackpadGestureController?
    private var trackpadCancellable: AnyCancellable?

    var trackpadGestureController: TrackpadGestureController? {
        get {
            trackpadGestureControllerProvider?() ?? directTrackpadGestureController
        }
        set {
            directTrackpadGestureController = newValue
        }
    }

    /// Persists + applies a config snapshot. Coalesced: see `configFlushDelay` / `flushPendingConfig()`.
    let onChange: (AppConfig) -> Void
    var actionPickerWindowController: ActionPickerWindowController?
    var riskyPrimaryButtonConfirmer: ((MouseButton) -> Bool)?
    var inlineErrorHandler: ((String) -> Void)?
    var actionPickerPresenter: ((@escaping @MainActor (UserAction?) -> Void) -> Void)?

    private var isCommittingLocalChange = false

    private let configFlushDelay: Duration
    private var configFlushTask: Task<Void, Never>?
    private(set) var hasPendingConfigFlush = false

    init(
        config: AppConfig,
        actionRunner: ActionRunner,
        trackpadGestureController: TrackpadGestureController? = nil,
        trackpadGestureControllerProvider: (() -> TrackpadGestureController?)? = nil,
        configFlushDelay: Duration = SettingsViewModel.defaultConfigFlushDelay,
        onChange: @escaping (AppConfig) -> Void
    ) {
        self.config = config
        self.actionRunner = actionRunner
        self.directTrackpadGestureController = trackpadGestureController
        self.trackpadGestureControllerProvider = trackpadGestureControllerProvider
        self.configFlushDelay = configFlushDelay
        self.onChange = onChange

        self.trackpadCancellable = NotificationCenter.default
            .publisher(for: RuntimeManager.trackpadControllerDidChangeNotification)
            .sink { [weak self] notification in
                self?.objectWillChange.send()
                self?.directTrackpadGestureController = notification.object as? TrackpadGestureController
            }
    }

    /// Mutates the config in place (single publish + single coalesced write) instead of
    /// building a full copy of the config for every control change.
    func mutateConfig(_ mutate: (inout AppConfig) -> Void) {
        mutate(&config)
    }

    func updateConfigSilently(_ newConfig: AppConfig) {
        isCommittingLocalChange = true
        defer { isCommittingLocalChange = false }
        config = newConfig
    }

    // MARK: - Trackpad capture mode

    /// Persists the capture mode through the normal config path (Core normalizes unsupported modes).
    func setCaptureMode(_ mode: TrackpadCaptureMode) {
        config.trackpad.setCaptureMode(mode)
    }

    // MARK: - Coalesced persistence

    /// Arms (or re-arms) the coalesced write. Repeated edits inside `configFlushDelay` emit only once.
    func scheduleConfigFlush() {
        hasPendingConfigFlush = true
        configFlushTask?.cancel()

        let delay = configFlushDelay
        configFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.flushPendingConfig()
        }
    }

    /// Emits the pending config right away (window close, app termination, tests).
    func flushPendingConfig() {
        configFlushTask?.cancel()
        configFlushTask = nil
        guard hasPendingConfigFlush else { return }
        hasPendingConfigFlush = false
        onChange(config)
    }

    func confirmRiskyPrimaryButton(_ button: MouseButton) -> Bool {
        if let riskyPrimaryButtonConfirmer {
            return riskyPrimaryButtonConfirmer(button)
        }
        let alert = NSAlert()
        alert.messageText = "Bật \(button.displayName) làm phím bổ trợ giữ?"
        alert.informativeText = "\(button.displayName) được dùng thường xuyên. Bật nó làm phím bổ trợ giữ có thể ảnh hưởng đến thao tác bấm thông thường."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Vẫn bật")
        alert.addButton(withTitle: "Huỷ")
        return alert.runModal() == .alertFirstButtonReturn
    }

    @discardableResult
    func togglePrimaryModifier(button: MouseButton, enabled: Bool) -> Bool {
        if enabled, button.needsPrimaryWarning, !confirmRiskyPrimaryButton(button) {
            objectWillChange.send()
            return false
        }
        mutateConfig { $0.holdCombo.setLayerEnabled(enabled, for: button) }
        return true
    }

    func showInlineError(_ message: String) {
        if let inlineErrorHandler {
            inlineErrorHandler(message)
            return
        }
        presentInlineError(message)
    }

    /// Publishes an error for the inline banner instead of blocking the app with an alert.
    func presentInlineError(_ message: String) {
        inlineErrorMessage = message
    }

    func dismissInlineError() {
        inlineErrorMessage = nil
    }

    func gestureCanRunInSelectedMode(_ gesture: TrackpadGestureID) -> Bool {
        gesture.canRun(captureMode: config.trackpad.captureMode)
    }

    func showActionPicker(completion: @escaping @MainActor (UserAction?) -> Void) {
        if let actionPickerPresenter {
            actionPickerPresenter(completion)
            return
        }
        if let existing = actionPickerWindowController, let window = existing.window, window.isVisible {
            existing.close()
        }
        let picker = ActionPickerWindowController(
            onCancel: { [weak self] in
                self?.actionPickerWindowController = nil
                self?.objectWillChange.send()
            },
            completion: { [weak self] action in
                completion(action)
                self?.actionPickerWindowController = nil
            }
        )
        actionPickerWindowController = picker
        picker.showWindow(nil)
    }
}
