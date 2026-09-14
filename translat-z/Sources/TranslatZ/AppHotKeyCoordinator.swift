import Foundation

struct AppHotKeyActions {
    let selectionTranslate: () -> Void
    let searchSelection: () -> Void
    let hoverTranslate: () -> Void
    let showClipz: () -> Void
    let clipzCapture: () -> Void
    let clipzWindowCapture: () -> Void
    let clipzOCR: () -> Void
    let uiDebugCapture: () -> Void
    let uiDebugWindowCapture: () -> Void
    let screenRecordWindow: () -> Void
}

@MainActor
final class AppHotKeyCoordinator {
    func registerAll(
        manager: TranslationManager,
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings,
        actions: AppHotKeyActions
    ) {
        HotKeyManager.shared.unregisterAll()

        let registrations = makeRegistrations(
            manager: manager,
            appSettings: appSettings,
            screenRecordingSettings: screenRecordingSettings,
            actions: actions
        )

        for registration in registrations {
            let registered = HotKeyManager.shared.register(
                id: registration.id,
                shortcut: registration.shortcut,
                callback: registration.action
            )

            if !registered {
                print("Unable to register \(registration.name) shortcut: \(registration.shortcutText)")
            }
        }
    }

    private func makeRegistrations(
        manager _: TranslationManager,
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings,
        actions: AppHotKeyActions
    ) -> [AppHotKeyRegistration] {
        var registrations: [AppHotKeyRegistration] = []

        if appSettings.enableSelectionTranslateHotkey,
           let shortcut = appSettings.selectionTranslateShortcut
        {
            registrations.append(.init(
                id: 1,
                name: "translate",
                shortcut: shortcut,
                shortcutText: appSettings.selectionTranslateShortcutText,
                action: actions.selectionTranslate
            ))
        }

        if let shortcut = appSettings.searchSelectionShortcut {
            registrations.append(.init(
                id: 6,
                name: "search",
                shortcut: shortcut,
                shortcutText: appSettings.searchSelectionShortcutText,
                action: actions.searchSelection
            ))
        }

        if appSettings.enableHoverTranslateHotkey,
           let shortcut = appSettings.hoverTranslateShortcut
        {
            registrations.append(.init(
                id: 3,
                name: "hover",
                shortcut: shortcut,
                shortcutText: appSettings.hoverTranslateShortcutText,
                action: actions.hoverTranslate
            ))
        }

        if appSettings.enableClipboardHistory,
           let shortcut = appSettings.clipzShortcut
        {
            registrations.append(.init(
                id: 4,
                name: "Clipz",
                shortcut: shortcut,
                shortcutText: appSettings.clipzShortcutText,
                action: actions.showClipz
            ))
        }

        if appSettings.enableClipboardHistory,
           let shortcut = appSettings.clipzCaptureShortcut
        {
            registrations.append(.init(
                id: 5,
                name: "Clipz capture",
                shortcut: shortcut,
                shortcutText: appSettings.clipzCaptureShortcutText,
                action: actions.clipzCapture
            ))
        }

        if appSettings.enableClipboardHistory,
           let shortcut = appSettings.clipzWindowCaptureShortcut
        {
            registrations.append(.init(
                id: 9,
                name: "Clipz window capture",
                shortcut: shortcut,
                shortcutText: appSettings.clipzWindowCaptureShortcutText,
                action: actions.clipzWindowCapture
            ))
        }

        if appSettings.enableClipboardHistory,
           let shortcut = appSettings.clipzOCRShortcut
        {
            registrations.append(.init(
                id: 7,
                name: "Clipz OCR",
                shortcut: shortcut,
                shortcutText: appSettings.clipzOCRShortcutText,
                action: actions.clipzOCR
            ))
        }

        if appSettings.enableClipboardHistory,
           let shortcut = appSettings.uiDebugCaptureShortcut
        {
            registrations.append(.init(
                id: 8,
                name: "AI UI debug",
                shortcut: shortcut,
                shortcutText: appSettings.uiDebugCaptureShortcutText,
                action: actions.uiDebugCapture
            ))
        }

        if appSettings.enableClipboardHistory,
           let shortcut = appSettings.uiDebugWindowCaptureShortcut
        {
            registrations.append(.init(
                id: 10,
                name: "AI UI debug window",
                shortcut: shortcut,
                shortcutText: appSettings.uiDebugWindowCaptureShortcutText,
                action: actions.uiDebugWindowCapture
            ))
        }

        if let shortcut = screenRecordingSettings.windowShortcut {
            registrations.append(.init(
                id: 12,
                name: "screen recording window",
                shortcut: shortcut,
                shortcutText: screenRecordingSettings.windowShortcutText,
                action: actions.screenRecordWindow
            ))
        }

        return registrations
    }
}

private struct AppHotKeyRegistration {
    let id: UInt32
    let name: String
    let shortcut: AppShortcut
    let shortcutText: String
    let action: () -> Void
}
