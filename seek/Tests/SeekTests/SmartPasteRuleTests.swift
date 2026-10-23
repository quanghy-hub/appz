import AppKit
import Testing
@testable import Seek

@Suite("SmartPasteRule")
struct SmartPasteRuleTests {
    @Test func commandVIsDetected() {
        #expect(SmartPasteRule.isCommandV(type: .keyDown, keyCode: 9, modifiers: [.command]))
        #expect(SmartPasteRule.isCommandV(type: .keyDown, keyCode: 9, modifiers: [.command, .capsLock]))
    }

    @Test func otherKeyCombosAreIgnored() {
        #expect(!SmartPasteRule.isCommandV(type: .keyUp, keyCode: 9, modifiers: [.command]))
        #expect(!SmartPasteRule.isCommandV(type: .keyDown, keyCode: 9, modifiers: [.control]))
        #expect(!SmartPasteRule.isCommandV(type: .keyDown, keyCode: 9, modifiers: [.command, .shift]))
        #expect(!SmartPasteRule.isCommandV(type: .keyDown, keyCode: 8, modifiers: [.command]))
    }

    @Test func onlyTerminalsAreTargeted() {
        #expect(SmartPasteRule.isTerminal("com.mitchellh.ghostty"))
        #expect(SmartPasteRule.isTerminal("com.apple.Terminal"))
        #expect(!SmartPasteRule.isTerminal("com.apple.Safari"))
        #expect(!SmartPasteRule.isTerminal(nil))
    }

    @Test func onlyImageOnlyClipboardIsRemapped() {
        #expect(SmartPasteRule.shouldSendControlV(clipboardHasText: false, clipboardHasImage: true))
        #expect(!SmartPasteRule.shouldSendControlV(clipboardHasText: true, clipboardHasImage: true))
        #expect(!SmartPasteRule.shouldSendControlV(clipboardHasText: true, clipboardHasImage: false))
        #expect(!SmartPasteRule.shouldSendControlV(clipboardHasText: false, clipboardHasImage: false))
    }
}
