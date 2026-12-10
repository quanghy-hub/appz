/// An editable draft for a sensitive credential field.
///
/// Keeps an in-flight `text` separate from the last-committed value so that
/// writes to the backing store (e.g. Keychain) happen only on explicit commit,
/// not on every keystroke.
struct CredentialDraft: Equatable {
    /// The text currently shown in the field (editable).
    var text: String

    /// The last value that was committed to the backing store.
    private(set) var committed: String

    /// Creates a draft whose `text` and `committed` are both set to `committed`.
    init(committed: String) {
        text = committed
        self.committed = committed
    }

    /// `true` when `text` differs from `committed`.
    var isDirty: Bool {
        text != committed
    }

    /// Commits the current `text` to `committed` when the draft is dirty.
    ///
    /// - Returns: The new committed value when a commit occurred, `nil` when
    ///   `text == committed` (no-op).
    @discardableResult
    mutating func commit() -> String? {
        guard isDirty else { return nil }
        committed = text
        return committed
    }

    /// Resets both `text` and `committed` to `committed`.
    mutating func reset(to newCommitted: String) {
        committed = newCommitted
        text = newCommitted
    }
}
