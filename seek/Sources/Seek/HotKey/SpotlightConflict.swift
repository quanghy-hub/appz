import AppKit
import AppzFoundation
import AppzHotKey
import Foundation

enum SpotlightConflict {
    /// Injectable reader — returns the `AppleSymbolicHotKeys` dictionary.
    /// Live default reads the real system domain; tests supply their own.
    typealias HotKeyDictionaryReader = @Sendable () -> [String: Any]?

    static let liveReader: HotKeyDictionaryReader = {
        UserDefaults(suiteName: "com.apple.symbolichotkeys")?
            .dictionary(forKey: "AppleSymbolicHotKeys")
    }

    static func isSpotlightHotKeyEnabled(reader: HotKeyDictionaryReader = liveReader) -> Bool {
        let entry = reader()?["64"] as? [String: Any]
        return (entry?["enabled"] as? Bool) ?? true
    }

    static func conflicts(
        with shortcut: AppzShortcut?,
        reader: HotKeyDictionaryReader = SpotlightConflict.liveReader
    ) -> Bool {
        guard let shortcut, shortcut.keyCode == 49, shortcut.modifiers == [.command] else {
            return false
        }
        return isSpotlightHotKeyEnabled(reader: reader)
    }

    @MainActor
    static func openKeyboardShortcutsSettings() {
        SystemSettingsURLs.open(SystemSettingsURLs.keyboard)
    }
}
