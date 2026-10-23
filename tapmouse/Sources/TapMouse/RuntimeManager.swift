import AppKit
import AppzPermissions
import TapMouseCore

@MainActor
final class RuntimeManager {
    let mappingEngine = MappingEngine()
    let actionRunner = ActionRunner()

    private var eventTapController: EventTapController?
    private(set) var trackpadGestureController: TrackpadGestureController?
    private(set) var isPaused = false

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

        eventTapController = EventTapController(
            holdComboSettings: config.holdCombo,
            buttonActionSettings: config.buttonActions,
            mouseScrollSettings: config.mouseScroll,
            mappingEngine: mappingEngine,
            actionRunner: actionRunner
        )
        eventTapController?.start()
        tapMouseLog("Event tap started")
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
        NativeTrackpadPreferenceGuard.restoreAll()
    }

    func resume(config: AppConfig) {
        isPaused = false
        tapMouseLog("TapMouse resumed")
        NativeTrackpadPreferenceGuard.sync(with: config.trackpad)
        startEventTap(config: config)
        startTrackpadGestures(config: config)
    }
}
