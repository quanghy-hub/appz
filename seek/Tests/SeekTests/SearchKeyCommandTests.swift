import Testing

@Suite("SearchKeyCommand")
struct SearchKeyCommandTests {
    // MARK: - Named key code constants

    @Test func upArrowKeyCode() {
        #expect(SearchKeyCommand.KeyCode.upArrow == 126)
    }

    @Test func downArrowKeyCode() {
        #expect(SearchKeyCommand.KeyCode.downArrow == 125)
    }

    @Test func returnKeyCode() {
        #expect(SearchKeyCommand.KeyCode.returnKey == 36)
    }

    @Test func keypadEnterKeyCode() {
        #expect(SearchKeyCommand.KeyCode.keypadEnter == 76)
    }

    @Test func escapeKeyCode() {
        #expect(SearchKeyCommand.KeyCode.escape == 53)
    }

    // MARK: - Up / Down arrows

    @Test func upArrowProducesMoveUp() {
        let cmd = SearchKeyCommand.command(keyCode: 126, commandModifier: false)
        guard case .moveUp = cmd else {
            Issue.record("Expected .moveUp, got \(String(describing: cmd))")
            return
        }
    }

    @Test func upArrowWithCommandStillMoveUp() {
        // Modifier should not affect arrow behaviour
        let cmd = SearchKeyCommand.command(keyCode: 126, commandModifier: true)
        guard case .moveUp = cmd else {
            Issue.record("Expected .moveUp, got \(String(describing: cmd))")
            return
        }
    }

    @Test func downArrowProducesMoveDown() {
        let cmd = SearchKeyCommand.command(keyCode: 125, commandModifier: false)
        guard case .moveDown = cmd else {
            Issue.record("Expected .moveDown, got \(String(describing: cmd))")
            return
        }
    }

    @Test func downArrowWithCommandStillMoveDown() {
        let cmd = SearchKeyCommand.command(keyCode: 125, commandModifier: true)
        guard case .moveDown = cmd else {
            Issue.record("Expected .moveDown, got \(String(describing: cmd))")
            return
        }
    }

    // MARK: - Return / Keypad Enter

    @Test func returnKeyNoModifierIsConfirmWithoutCommand() throws {
        let cmd = try #require(SearchKeyCommand.command(keyCode: 36, commandModifier: false))
        guard case let .confirm(withCmd) = cmd else {
            Issue.record("Expected .confirm, got \(cmd)")
            return
        }
        #expect(withCmd == false)
    }

    @Test func returnKeyWithCommandIsConfirmWithCommand() throws {
        let cmd = try #require(SearchKeyCommand.command(keyCode: 36, commandModifier: true))
        guard case let .confirm(withCmd) = cmd else {
            Issue.record("Expected .confirm, got \(cmd)")
            return
        }
        #expect(withCmd == true)
    }

    @Test func keypadEnterNoModifierIsConfirmWithoutCommand() throws {
        let cmd = try #require(SearchKeyCommand.command(keyCode: 76, commandModifier: false))
        guard case let .confirm(withCmd) = cmd else {
            Issue.record("Expected .confirm, got \(cmd)")
            return
        }
        #expect(withCmd == false)
    }

    @Test func keypadEnterWithCommandIsConfirmWithCommand() throws {
        let cmd = try #require(SearchKeyCommand.command(keyCode: 76, commandModifier: true))
        guard case let .confirm(withCmd) = cmd else {
            Issue.record("Expected .confirm, got \(cmd)")
            return
        }
        #expect(withCmd == true)
    }

    // MARK: - Escape

    @Test func escapeProducesCancel() {
        let cmd = SearchKeyCommand.command(keyCode: 53, commandModifier: false)
        guard case .cancel = cmd else {
            Issue.record("Expected .cancel, got \(String(describing: cmd))")
            return
        }
    }

    @Test func escapeWithCommandStillCancel() {
        let cmd = SearchKeyCommand.command(keyCode: 53, commandModifier: true)
        guard case .cancel = cmd else {
            Issue.record("Expected .cancel, got \(String(describing: cmd))")
            return
        }
    }

    // MARK: - Unknown keys return nil

    @Test func unknownKeyReturnsNil() {
        // Key code 0 (A) is not handled
        #expect(SearchKeyCommand.command(keyCode: 0, commandModifier: false) == nil)
    }

    @Test func anotherUnknownKeyReturnsNil() {
        #expect(SearchKeyCommand.command(keyCode: 49, commandModifier: false) == nil) // space
    }

    @Test func modifierOnlyKeyReturnsNil() {
        #expect(SearchKeyCommand.command(keyCode: 55, commandModifier: false) == nil) // ⌘ key itself
    }
}
