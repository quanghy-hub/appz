import AppKit
import Testing

@Suite("ClipboardPanelKeyboard")
struct ClipboardPanelKeyboardTests {
    private func command(
        _ keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        isEditingSearch: Bool = false,
        hasMarkedText: Bool = false
    ) -> ClipboardPanelKeyCommand? {
        ClipboardPanelKeyboard.command(
            keyCode: keyCode,
            modifiers: modifiers,
            isEditingSearch: isEditingSearch,
            hasMarkedText: hasMarkedText
        )
    }

    @Test("Return dán item đang focus; ⌘Return dán plain text")
    func returnVariants() {
        #expect(command(36) == .pasteFocused)
        #expect(command(76) == .pasteFocused)
        #expect(command(36, modifiers: .command) == .pasteFocusedPlain)
        #expect(command(36, hasMarkedText: true) == nil)
        #expect(command(36, modifiers: .command, hasMarkedText: true) == nil)
    }

    @Test("Space mở preview khi không gõ tìm kiếm; khi gõ thì là phím cách thường")
    func spacePreview() {
        #expect(command(49) == .previewFocused)
        #expect(command(49, isEditingSearch: true) == nil)
        #expect(command(49, hasMarkedText: true) == nil)
    }

    @Test("⌘C copy khi không gõ tìm kiếm; khi gõ thì nhường cho ô tìm kiếm")
    func commandCopy() {
        #expect(command(8, modifiers: .command) == .copyFocused)
        #expect(command(8, modifiers: .command, isEditingSearch: true) == nil)
        #expect(command(8) == nil)
    }

    @Test("Các phím cũ giữ nguyên: ⌘F tìm kiếm, Esc đóng, mũi tên di chuyển")
    func existingCommandsUnchanged() {
        #expect(command(3, modifiers: .command) == .focusSearch)
        #expect(command(53) == .close)
        #expect(command(126) == .moveFocus(by: -1))
        #expect(command(125) == .moveFocus(by: 1))
    }
}
