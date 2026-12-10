import AppzHotKey
import Foundation

struct AppHotKeySnapshot: Equatable {
    let shortcut: AppzShortcut?
    let isEnabled: Bool
}

struct AppHotKeyRegistrationPlan: Equatable {
    let selectionTranslate: AppHotKeySnapshot
    let searchSelection: AppHotKeySnapshot
    let hoverTranslate: AppHotKeySnapshot
    let showClipz: AppHotKeySnapshot
    let clipzCapture: AppHotKeySnapshot
    let clipzWindowCapture: AppHotKeySnapshot
    let clipzOCR: AppHotKeySnapshot
    #if DEBUG
        let uiDebugCapture: AppHotKeySnapshot
        let uiDebugWindowCapture: AppHotKeySnapshot
    #endif
    let screenRecordWindow: AppHotKeySnapshot

    @MainActor
    static func make(
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings
    ) -> AppHotKeyRegistrationPlan {
        let clipzEnabled = appSettings.enableClipboardHistory
        #if DEBUG
            return AppHotKeyRegistrationPlan(
                selectionTranslate: AppHotKeySnapshot(shortcut: appSettings.selectionTranslateShortcut, isEnabled: appSettings.enableSelectionTranslateHotkey),
                searchSelection: AppHotKeySnapshot(shortcut: appSettings.searchSelectionShortcut, isEnabled: true),
                hoverTranslate: AppHotKeySnapshot(shortcut: appSettings.hoverTranslateShortcut, isEnabled: appSettings.enableHoverTranslateHotkey),
                showClipz: AppHotKeySnapshot(shortcut: appSettings.clipzShortcut, isEnabled: clipzEnabled),
                clipzCapture: AppHotKeySnapshot(shortcut: appSettings.clipzCaptureShortcut, isEnabled: clipzEnabled),
                clipzWindowCapture: AppHotKeySnapshot(shortcut: appSettings.clipzWindowCaptureShortcut, isEnabled: clipzEnabled),
                clipzOCR: AppHotKeySnapshot(shortcut: appSettings.clipzOCRShortcut, isEnabled: clipzEnabled),
                uiDebugCapture: AppHotKeySnapshot(shortcut: appSettings.uiDebugCaptureShortcut, isEnabled: clipzEnabled),
                uiDebugWindowCapture: AppHotKeySnapshot(shortcut: appSettings.uiDebugWindowCaptureShortcut, isEnabled: clipzEnabled),
                screenRecordWindow: AppHotKeySnapshot(shortcut: screenRecordingSettings.windowShortcut, isEnabled: true)
            )
        #else
            return AppHotKeyRegistrationPlan(
                selectionTranslate: AppHotKeySnapshot(shortcut: appSettings.selectionTranslateShortcut, isEnabled: appSettings.enableSelectionTranslateHotkey),
                searchSelection: AppHotKeySnapshot(shortcut: appSettings.searchSelectionShortcut, isEnabled: true),
                hoverTranslate: AppHotKeySnapshot(shortcut: appSettings.hoverTranslateShortcut, isEnabled: appSettings.enableHoverTranslateHotkey),
                showClipz: AppHotKeySnapshot(shortcut: appSettings.clipzShortcut, isEnabled: clipzEnabled),
                clipzCapture: AppHotKeySnapshot(shortcut: appSettings.clipzCaptureShortcut, isEnabled: clipzEnabled),
                clipzWindowCapture: AppHotKeySnapshot(shortcut: appSettings.clipzWindowCaptureShortcut, isEnabled: clipzEnabled),
                clipzOCR: AppHotKeySnapshot(shortcut: appSettings.clipzOCRShortcut, isEnabled: clipzEnabled),
                screenRecordWindow: AppHotKeySnapshot(shortcut: screenRecordingSettings.windowShortcut, isEnabled: true)
            )
        #endif
    }
}
