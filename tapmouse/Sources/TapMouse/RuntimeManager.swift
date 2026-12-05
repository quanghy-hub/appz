import AppKit
import AppzPermissions
import TapMouseCore

@MainActor
final class RuntimeManager {
    static let trackpadControllerDidChangeNotification = Notification.Name(
        "TapMouseRuntimeTrackpadControllerDidChange"
    )

    let mappingEngine = MappingEngine()
    let actionRunner = ActionRunner()

    private var eventTapController: EventTapController?
    private(set) var trackpadGestureController: TrackpadGestureController? {
        didSet {
            NotificationCenter.default.post(
                name: Self.trackpadControllerDidChangeNotification,
                object: trackpadGestureController
            )
        }
    }

    private(set) var isPaused = false

    var trackpadGestureControllerProvider: () -> TrackpadGestureController? {
        { [weak self] in self?.trackpadGestureController }
    }

    private let preferenceGuardSync: (TrackpadSettings) -> Void
    private let preferenceGuardRestore: () -> Void
    private let retryPolicy: EventTapRetryPolicy
    /// Số lần đã thử tạo event tap cho lượt start hiện tại (1-based).
    private(set) var eventTapStartAttempt = 0

    init(
        preferenceGuardSync: @escaping (TrackpadSettings) -> Void = { NativeTrackpadPreferenceGuard.sync(with: $0) },
        preferenceGuardRestore: @escaping () -> Void = { NativeTrackpadPreferenceGuard.restoreAll(timeout: 0) },
        retryPolicy: EventTapRetryPolicy = .default
    ) {
        self.preferenceGuardSync = preferenceGuardSync
        self.preferenceGuardRestore = preferenceGuardRestore
        self.retryPolicy = retryPolicy
    }

    func startEventTap(config: AppConfig) {
        guard !isPaused else {
            tapMouseLog("Event tap not started: TapMouse is paused")
            return
        }

        guard MacPermissionType.accessibility.isGranted else {
            tapMouseLog("Event tap not started: Accessibility permission is not trusted")
            return
        }

        guard eventTapController == nil else {
            return
        }

        eventTapStartAttempt = 0
        attemptStartEventTap(config: config)
    }

    /// Một lần thử tạo event tap; fail thì hẹn thử lại (bounded backoff) trên main run loop.
    /// Trước đây `tapCreate` fail bị bỏ qua mà vẫn log "Event tap started", không bao giờ retry.
    private func attemptStartEventTap(config: AppConfig) {
        guard !isPaused, eventTapController == nil else {
            return
        }

        eventTapStartAttempt += 1
        let attempt = eventTapStartAttempt
        let controller = EventTapController(
            holdComboSettings: config.holdCombo,
            buttonActionSettings: config.buttonActions,
            mouseScrollSettings: config.mouseScroll,
            mappingEngine: mappingEngine,
            actionRunner: actionRunner
        )

        guard controller.start() else {
            if let delay = retryPolicy.delay(afterFailedAttempt: attempt) {
                tapMouseLog(
                    "Event tap start failed (attempt \(attempt)/\(retryPolicy.maximumAttempts)); retrying in \(delay)s"
                )
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.attemptStartEventTap(config: config)
                }
            } else {
                tapMouseLog(
                    "Event tap start failed after \(attempt) attempt(s); mouse features disabled until restart/resume"
                )
            }
            return
        }

        eventTapController = controller
        tapMouseLog("Event tap started (attempt \(attempt)/\(retryPolicy.maximumAttempts))")
    }

    func startTrackpadGestures(config: AppConfig) {
        guard !isPaused else {
            tapMouseLog("Trackpad gestures not started: TapMouse is paused")
            return
        }

        guard trackpadGestureController == nil else {
            return
        }

        trackpadGestureController = TrackpadGestureController(
            settings: config.trackpad,
            actionRunner: actionRunner
        )
        trackpadGestureController?.start()
    }

    func applyConfig(_ config: AppConfig) {
        actionRunner.updateMouseScrollSettings(config.mouseScroll)
        eventTapController?.updateSettings(
            holdCombo: config.holdCombo,
            buttonActions: config.buttonActions,
            mouseScroll: config.mouseScroll
        )
        trackpadGestureController?.updateSettings(config.trackpad)
    }

    func pause() {
        isPaused = true
        tapMouseLog("TapMouse paused")
        eventTapController?.stop()
        eventTapController = nil
        trackpadGestureController?.stop()
        trackpadGestureController = nil
        preferenceGuardRestore()
    }

    func resume(config: AppConfig) {
        isPaused = false
        tapMouseLog("TapMouse resumed")
        preferenceGuardSync(config.trackpad)
        startEventTap(config: config)
        startTrackpadGestures(config: config)
    }
}
