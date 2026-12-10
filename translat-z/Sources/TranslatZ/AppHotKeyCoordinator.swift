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
        manager: TranslationManager,
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings,
        actions: AppHotKeyActions,
        force: Bool = false
    ) {
        let newPlan = AppHotKeyRegistrationPlan.make(
            appSettings: appSettings,
            screenRecordingSettings: screenRecordingSettings
        )

        if !force, let lastPlan, lastPlan == newPlan {
            return
        }
        lastPlan = newPlan

        registrar.unregisterAll()

        let registrations = makeRegistrations(
            manager: manager,
            appSettings: appSettings,
            screenRecordingSettings: screenRecordingSettings,
            actions: actions
        )

        for registration in registrations {
            let id = registrar.register(shortcut: registration.shortcut, action: registration.action)
            if id == nil {
                os_log(
                    .error,
                    log: OSLog(subsystem: "com.best.translatz", category: "capture"),
                    "Unable to register shortcut: %{public}@",
                    registration.name
                )
            }
        }
    }

    private func makeRegistrations(
        manager _: TranslationManager,
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings,
        actions: AppHotKeyActions
    ) -> [AppHotKeyRegistration] {
        // Giữ đúng thứ tự đăng ký: phím tắt trùng nhau thì phím đăng ký trước được giữ.
        let screenRecording = AppHotKeyCandidate(
            isEnabled: true,
            name: "screen recording window",
            shortcut: screenRecordingSettings.windowShortcut,
            shortcutText: screenRecordingSettings.windowShortcutText,
            action: actions.screenRecordWindow
        )
        let candidates = translationCandidates(appSettings: appSettings, actions: actions)
            + clipzCandidates(appSettings: appSettings, actions: actions)
            + [screenRecording]

        return candidates.compactMap { candidate in
            guard candidate.isEnabled, let shortcut = candidate.shortcut else { return nil }
            return AppHotKeyRegistration(
                name: candidate.name,
                shortcut: shortcut,
                shortcutText: candidate.shortcutText,
                action: candidate.action
            )
        }
    }

    private func translationCandidates(appSettings: AppSettings, actions: AppHotKeyActions) -> [AppHotKeyCandidate] {
        [
            .init(
                isEnabled: appSettings.enableSelectionTranslateHotkey,
                name: "translate",
                shortcut: appSettings.selectionTranslateShortcut,
                shortcutText: appSettings.selectionTranslateShortcutText,
                action: actions.selectionTranslate
            ),
            .init(
                isEnabled: true,
                name: "search",
                shortcut: appSettings.searchSelectionShortcut,
                shortcutText: appSettings.searchSelectionShortcutText,
                action: actions.searchSelection
            ),
            .init(
                isEnabled: appSettings.enableHoverTranslateHotkey,
                name: "hover",
                shortcut: appSettings.hoverTranslateShortcut,
                shortcutText: appSettings.hoverTranslateShortcutText,
                action: actions.hoverTranslate
            )
        ]
    }

    private func clipzCandidates(appSettings: AppSettings, actions: AppHotKeyActions) -> [AppHotKeyCandidate] {
        let clipz = appSettings.enableClipboardHistory
        var candidates: [AppHotKeyCandidate] = [
            .init(
                isEnabled: clipz,
                name: "Clipz",
                shortcut: appSettings.clipzShortcut,
                shortcutText: appSettings.clipzShortcutText,
                action: actions.showClipz
            ),
            .init(
                isEnabled: clipz,
                name: "Clipz capture",
                shortcut: appSettings.clipzCaptureShortcut,
                shortcutText: appSettings.clipzCaptureShortcutText,
                action: actions.clipzCapture
            ),
            .init(
                isEnabled: clipz,
                name: "Clipz window capture",
                shortcut: appSettings.clipzWindowCaptureShortcut,
                shortcutText: appSettings.clipzWindowCaptureShortcutText,
                action: actions.clipzWindowCapture
            ),
            .init(
                isEnabled: clipz,
                name: "Clipz OCR",
                shortcut: appSettings.clipzOCRShortcut,
                shortcutText: appSettings.clipzOCRShortcutText,
                action: actions.clipzOCR
            )
        ]
        #if DEBUG
            candidates.append(AppHotKeyCandidate(
                isEnabled: clipz,
                name: "AI UI debug",
                shortcut: appSettings.uiDebugCaptureShortcut,
                shortcutText: appSettings.uiDebugCaptureShortcutText,
                action: actions.uiDebugCapture
            ))
            candidates.append(AppHotKeyCandidate(
                isEnabled: clipz,
                name: "AI UI debug window",
                shortcut: appSettings.uiDebugWindowCaptureShortcut,
                shortcutText: appSettings.uiDebugWindowCaptureShortcutText,
                action: actions.uiDebugWindowCapture
            ))
        #endif
        return candidates
    }
}

/// Một phím tắt có thể đăng ký: chỉ đăng ký khi `isEnabled` và chuỗi đã lưu parse được.
private struct AppHotKeyCandidate {
    let isEnabled: Bool
    let name: String
    let shortcut: AppzShortcut?
    let shortcutText: String
    let action: () -> Void
}

private struct AppHotKeyRegistration {
    let name: String
    let shortcut: AppzShortcut
    let shortcutText: String
    let action: () -> Void
}
