import AppKit
import Combine
import SwiftUI
import TapMouseCore

@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var config: AppConfig {
        didSet {
            if !isCommittingLocalChange {
                onChange(config)
            }
        }
    }

    @Published var selectedSection: SettingsSection = .mouse
    @Published var selectedSettingsDetailGroup: SettingsDetailGroup = .mouse
    @Published var selectedPrimaryButton: MouseButton = .button3
    @Published var selectedFingerCount: TrackpadFingerCount = .two
    @Published var selectedSpecialPosition: TrackpadGestureKind = .leftEdgeForceTop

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

    let onChange: (AppConfig) -> Void
    var actionPickerWindowController: ActionPickerWindowController?
    var riskyPrimaryButtonConfirmer: ((MouseButton) -> Bool)?
    var inlineErrorHandler: ((String) -> Void)?
    var actionPickerPresenter: ((@escaping @MainActor (UserAction?) -> Void) -> Void)?

    private var isCommittingLocalChange = false

    init(
        config: AppConfig,
        actionRunner: ActionRunner,
        trackpadGestureController: TrackpadGestureController? = nil,
        trackpadGestureControllerProvider: (() -> TrackpadGestureController?)? = nil,
        onChange: @escaping (AppConfig) -> Void
    ) {
        self.config = config
        self.actionRunner = actionRunner
        self.directTrackpadGestureController = trackpadGestureController
        self.trackpadGestureControllerProvider = trackpadGestureControllerProvider
        self.onChange = onChange

        self.trackpadCancellable = NotificationCenter.default
            .publisher(for: RuntimeManager.trackpadControllerDidChangeNotification)
            .sink { [weak self] notification in
                self?.objectWillChange.send()
                self?.directTrackpadGestureController = notification.object as? TrackpadGestureController
            }
    }

    func updateConfigSilently(_ newConfig: AppConfig) {
        isCommittingLocalChange = true
        defer { isCommittingLocalChange = false }
        config = newConfig
    }

    func confirmRiskyPrimaryButton(_ button: MouseButton) -> Bool {
        if let riskyPrimaryButtonConfirmer {
            return riskyPrimaryButtonConfirmer(button)
        }
        let alert = NSAlert()
        alert.messageText = "Enable \(button.displayName) as a hold modifier?"
        alert.informativeText = "\(button.displayName) is used frequently. Enabling it as a hold modifier may interfere with normal clicking."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Enable anyway")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    @discardableResult
    func togglePrimaryModifier(button: MouseButton, enabled: Bool) -> Bool {
        if enabled, button.needsPrimaryWarning, !confirmRiskyPrimaryButton(button) {
            objectWillChange.send()
            return false
        }
        var newConfig = config
        newConfig.holdCombo.setLayerEnabled(enabled, for: button)
        config = newConfig
        return true
    }

    func showInlineError(_ message: String) {
        if let inlineErrorHandler {
            inlineErrorHandler(message)
            return
        }
        let alert = NSAlert()
        alert.messageText = "TapMouse"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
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
