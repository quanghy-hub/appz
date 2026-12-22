import AppzHotKey
import Foundation

/// One hot-key registration candidate: registered only when enabled and its
/// stored shortcut text parses. Built once for every hotkey (see
/// `AppHotKeyRegistrationPlan.makeCandidates`); DEBUG just appends two more.
struct AppHotKeyCandidate {
    let isEnabled: Bool
    let name: String
    let shortcut: AppzShortcut?
    let shortcutText: String
    let action: () -> Void
}

struct AppHotKeySnapshot: Equatable {
    let name: String
    let shortcutText: String
    let isEnabled: Bool

    init(_ candidate: AppHotKeyCandidate) {
        name = candidate.name
        shortcutText = candidate.shortcutText
        isEnabled = candidate.isEnabled
    }
}

struct AppHotKeyRegistrationPlan: Equatable {
    let snapshots: [AppHotKeySnapshot]

    @MainActor
    static func make(
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings,
        actions: AppHotKeyActions
    ) -> AppHotKeyRegistrationPlan {
        AppHotKeyRegistrationPlan(snapshots: makeCandidates(
            appSettings: appSettings,
            screenRecordingSettings: screenRecordingSettings,
            actions: actions
        ).map(AppHotKeySnapshot.init))
    }

    @MainActor
    static func makeCandidates(
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings,
        actions: AppHotKeyActions
    ) -> [AppHotKeyCandidate] {
        let clipz = appSettings.enableClipboardHistory
        // Order matters: when shortcuts collide the earlier registration wins.
        var candidates: [AppHotKeyCandidate] = [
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
            ),
            .init(isEnabled: clipz, name: "Clipz", shortcut: appSettings.clipzShortcut, shortcutText: appSettings.clipzShortcutText, action: actions.showClipz),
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
        candidates.append(AppHotKeyCandidate(
            isEnabled: true,
            name: "screen recording window",
            shortcut: screenRecordingSettings.windowShortcut,
            shortcutText: screenRecordingSettings.windowShortcutText,
            action: actions.screenRecordWindow
        ))
        return candidates
    }
}
