import AppKit
import AppzFoundation
import AppzHotKey
import Foundation

enum SpotlightConflict {
    static func isSpotlightHotKeyEnabled() -> Bool {
        let entry = UserDefaults(suiteName: "com.apple.symbolichotkeys")?
            .dictionary(forKey: "AppleSymbolicHotKeys")?["64"] as? [String: Any]
        return (entry?["enabled"] as? Bool) ?? true
    }

    static func conflicts(with shortcut: AppzShortcut?) -> Bool {
        guard let shortcut, shortcut.keyCode == 49, shortcut.modifiers == [.command] else {
            return false
        }
        return isSpotlightHotKeyEnabled()
    }

    @MainActor
    static func openKeyboardShortcutsSettings() {
        SystemSettingsURLs.open(SystemSettingsURLs.keyboard)
    }
}
