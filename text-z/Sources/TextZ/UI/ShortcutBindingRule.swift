import AppzHotKey

/// Pure logic for updating a shortcut-text binding when the recorder fires.
enum ShortcutBindingRule {
    /// Returns the next value for the shortcut-text binding.
    ///
    /// - Parameters:
    ///   - current: The current stored shortcut string.
    ///   - recorderOutput: The `AppzShortcut?` emitted by the recorder field.
    ///   - allowsClearing: When `true`, a `nil` output resets to `""`;
    ///     when `false`, a `nil` output leaves `current` unchanged.
    /// - Returns:
    ///   - `recorderOutput.storageString` when the shortcut is a valid global hotkey.
    ///   - `""` when `recorderOutput` is `nil` and `allowsClearing` is `true`.
    ///   - `current` in all other cases (nil + not clearing, or invalid shortcut).
    static func nextText(
        current: String,
        recorderOutput: AppzShortcut?,
        allowsClearing: Bool
    ) -> String {
        guard let shortcut = recorderOutput else {
            return allowsClearing ? "" : current
        }
        guard shortcut.isValidGlobalHotKey else {
            return current
        }
        return shortcut.storageString
    }
}
