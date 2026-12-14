import AppzHotKey
import Foundation
import os.log

@MainActor
protocol AppHotKeyRegistrar: AnyObject {
    @discardableResult
    func register(shortcut: AppzShortcut, action: @escaping () -> Void) -> UInt32?
    func unregisterAll()
}

extension AppzGlobalHotKeyManager: AppHotKeyRegistrar {}

struct AppHotKeyActions {
    let selectionTranslate: () -> Void
    let searchSelection: () -> Void
    let hoverTranslate: () -> Void
    let showClipz: () -> Void
    let clipzCapture: () -> Void
    let clipzWindowCapture: () -> Void
    let clipzOCR: () -> Void
    #if DEBUG
        let uiDebugCapture: () -> Void
        let uiDebugWindowCapture: () -> Void
    #endif
    let screenRecordWindow: () -> Void
}

@MainActor
final class AppHotKeyCoordinator {
    private var lastPlan: AppHotKeyRegistrationPlan?
    let registrar: AppHotKeyRegistrar

    init(registrar: AppHotKeyRegistrar = AppzGlobalHotKeyManager.shared) {
        self.registrar = registrar
    }

    func registerAll(
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings,
        actions: AppHotKeyActions,
        force: Bool = false
    ) {
        let candidates = AppHotKeyRegistrationPlan.makeCandidates(
            appSettings: appSettings,
            screenRecordingSettings: screenRecordingSettings,
            actions: actions
        )
        let newPlan = AppHotKeyRegistrationPlan(snapshots: candidates.map(AppHotKeySnapshot.init))

        if !force, let lastPlan, lastPlan == newPlan {
            return
        }
        lastPlan = newPlan

        registrar.unregisterAll()

        for candidate in candidates {
            guard candidate.isEnabled, let shortcut = candidate.shortcut else { continue }
            let id = registrar.register(shortcut: shortcut, action: candidate.action)
            if id == nil {
                os_log(
                    .error,
                    log: OSLog(subsystem: "com.best.textz", category: "capture"),
                    "Unable to register shortcut: %{public}@",
                    candidate.name
                )
            }
        }
    }
}
