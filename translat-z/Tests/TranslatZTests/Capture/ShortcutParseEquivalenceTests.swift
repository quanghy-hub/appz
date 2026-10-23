import AppzHotKey
import XCTest

/// Chuỗi phím tắt Translat-Z đã lưu (định dạng của AppShortcut cũ) phải đọc ra đúng global hotkey với AppzShortcut.
/// Đối chiếu đầy đủ với parser cũ (47 phím x 15 tổ hợp modifier) đã chạy lúc chuyển sang AppzShortcut.
final class ShortcutParseEquivalenceTests: XCTestCase {
    private let command: UInt32 = 256
    private let shift: UInt32 = 512
    private let option: UInt32 = 2048
    private let control: UInt32 = 4096

    func testStoredDefaultsParseToSameHotKeys() {
        assertHotKey("option+d", keyCode: 2, modifiers: option)
        assertHotKey("option+c", keyCode: 8, modifiers: option)
        assertHotKey("option+g", keyCode: 5, modifiers: option)
        assertHotKey("option+h", keyCode: 4, modifiers: option)
        assertHotKey("option+shift+c", keyCode: 8, modifiers: option | shift)
        assertHotKey("option+shift+i", keyCode: 34, modifiers: option | shift)
        assertHotKey("option+shift+o", keyCode: 31, modifiers: option | shift)
        assertHotKey("option+shift+u", keyCode: 32, modifiers: option | shift)
        assertHotKey("option+shift+w", keyCode: 13, modifiers: option | shift)
        assertHotKey("control+option+w", keyCode: 13, modifiers: control | option)
    }

    func testLegacyRecorderStorageStrings() {
        assertHotKey("cmd+option+control+shift+space", keyCode: 49, modifiers: command | option | control | shift)
        assertHotKey("cmd+`", keyCode: 50, modifiers: command)
        assertHotKey("control+;", keyCode: 41, modifiers: control)
        assertHotKey("option + 5", keyCode: 23, modifiers: option)
        assertHotKey("⌘⇧K", keyCode: 40, modifiers: command | shift)
    }

    func testShortcutsWithoutModifierAreNotHotKeys() {
        XCTAssertNil(AppzShortcut.parseGlobalHotKey("d"))
        XCTAssertNil(AppzShortcut.parseGlobalHotKey("space"))
        XCTAssertNil(AppzShortcut.parseGlobalHotKey("option"))
        XCTAssertNil(AppzShortcut.parseGlobalHotKey(""))
    }

    private func assertHotKey(_ text: String, keyCode: UInt16, modifiers: UInt32, line: UInt = #line) {
        let shortcut = AppzShortcut.parseGlobalHotKey(text)
        XCTAssertEqual(shortcut?.keyCode, keyCode, text, line: line)
        XCTAssertEqual(shortcut?.carbonModifiers, modifiers, text, line: line)
    }
}
