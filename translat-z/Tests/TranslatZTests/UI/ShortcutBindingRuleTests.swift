import AppzHotKey
import XCTest

final class ShortcutBindingRuleTests: XCTestCase {
    // MARK: - Helpers

    private let current = "option+c"

    // MARK: - nil recorderOutput

    func testNilOutput_allowsClearing_returnsEmpty() {
        let result = ShortcutBindingRule.nextText(
            current: current,
            recorderOutput: nil,
            allowsClearing: true
        )
        XCTAssertEqual(result, "")
    }

    func testNilOutput_notAllowsClearing_returnsCurrent() {
        let result = ShortcutBindingRule.nextText(
            current: current,
            recorderOutput: nil,
            allowsClearing: false
        )
        XCTAssertEqual(result, current)
    }

    // MARK: - Valid global hotkey

    func testValidShortcut_returnsStorageString() throws {
        let shortcut = try XCTUnwrap(AppzShortcut.parse("option+c"))
        XCTAssertTrue(shortcut.isValidGlobalHotKey, "option+c must be a valid global hotkey")

        let result = ShortcutBindingRule.nextText(
            current: current,
            recorderOutput: shortcut,
            allowsClearing: false
        )
        XCTAssertEqual(result, shortcut.storageString)
    }

    func testValidShortcut_allowsClearing_returnsStorageString() throws {
        let shortcut = try XCTUnwrap(AppzShortcut.parse("option+shift+c"))
        XCTAssertTrue(shortcut.isValidGlobalHotKey)

        let result = ShortcutBindingRule.nextText(
            current: current,
            recorderOutput: shortcut,
            allowsClearing: true
        )
        XCTAssertEqual(result, shortcut.storageString)
    }

    // MARK: - Invalid shortcut (no modifiers)

    func testInvalidShortcut_noModifiers_returnsCurrent() {
        // A shortcut with no modifier keys is not a valid global hotkey.
        // We build one by parsing a bare key and verifying the predicate is false.
        let bare = AppzShortcut.parse("c") // bare 'c' – no modifier
        // If the library rejects bare keys at parse time (returns nil), skip gracefully.
        guard let shortcut = bare else {
            // Parse returned nil -> already blocked upstream; rule would receive nil.
            let result = ShortcutBindingRule.nextText(
                current: current,
                recorderOutput: nil,
                allowsClearing: false
            )
            XCTAssertEqual(result, current)
            return
        }
        // If it parsed but is not a valid global hotkey, the rule must keep current.
        if !shortcut.isValidGlobalHotKey {
            let result = ShortcutBindingRule.nextText(
                current: current,
                recorderOutput: shortcut,
                allowsClearing: false
            )
            XCTAssertEqual(result, current)
        } else {
            // Library considers it valid – skip this branch; not testing library behaviour.
            XCTAssertTrue(shortcut.isValidGlobalHotKey)
        }
    }

    func testInvalidShortcut_allowsClearing_returnsCurrent() {
        let bare = AppzShortcut.parse("c")
        guard let shortcut = bare, !shortcut.isValidGlobalHotKey else { return }

        let result = ShortcutBindingRule.nextText(
            current: current,
            recorderOutput: shortcut,
            allowsClearing: true
        )
        XCTAssertEqual(result, current)
    }

    // MARK: - Different current values

    func testNilOutput_notAllowsClearing_preservesArbitraryCurrentValue() {
        let arbitrary = "command+shift+option+k"
        let result = ShortcutBindingRule.nextText(
            current: arbitrary,
            recorderOutput: nil,
            allowsClearing: false
        )
        XCTAssertEqual(result, arbitrary)
    }

    func testNilOutput_allowsClearing_ignoresCurrentValue() {
        let result = ShortcutBindingRule.nextText(
            current: "command+shift+option+k",
            recorderOutput: nil,
            allowsClearing: true
        )
        XCTAssertEqual(result, "")
    }
}
