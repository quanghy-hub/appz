import Testing

// MARK: - H2d: copyPath command tests

@Suite("SearchKeyCommand copyPath")
struct SearchKeyCommandCopyPathTests {
    // Key code 8 = C

    /// ⌘C in folder mode, no text selection → copyPath(quoted: false)
    @Test func cmdCInFolderModeNoSelectionReturnsCopyPath() {
        let cmd = SearchKeyCommand.command(
            keyCode: 8, commandModifier: true,
            isFolderMode: true, hasTextSelection: false
        )
        #expect(cmd == .copyPath(quoted: false))
    }

    /// ⌘⇧C in folder mode, no text selection → copyPath(quoted: true)
    @Test func cmdShiftCInFolderModeNoSelectionReturnsCopyPathQuoted() {
        let cmd = SearchKeyCommand.command(
            keyCode: 8, commandModifier: true,
            isFolderMode: true, hasTextSelection: false, shiftModifier: true
        )
        #expect(cmd == .copyPath(quoted: true))
    }

    /// ⌘C in folder mode WITH text selection → nil (let field copy)
    @Test func cmdCInFolderModeWithSelectionReturnsNil() {
        let cmd = SearchKeyCommand.command(
            keyCode: 8, commandModifier: true,
            isFolderMode: true, hasTextSelection: true
        )
        #expect(cmd == nil)
    }

    /// ⌘C NOT in folder mode → nil (let field copy)
    @Test func cmdCNotInFolderModeReturnsNil() {
        let cmd = SearchKeyCommand.command(
            keyCode: 8, commandModifier: true,
            isFolderMode: false, hasTextSelection: false
        )
        #expect(cmd == nil)
    }

    /// ⌘⇧C NOT in folder mode → nil
    @Test func cmdShiftCNotInFolderModeReturnsNil() {
        let cmd = SearchKeyCommand.command(
            keyCode: 8, commandModifier: true,
            isFolderMode: false, hasTextSelection: false, shiftModifier: true
        )
        #expect(cmd == nil)
    }

    /// Plain C (no command) → nil (not handled)
    @Test func plainCReturnsNil() {
        let cmd = SearchKeyCommand.command(
            keyCode: 8, commandModifier: false,
            isFolderMode: true, hasTextSelection: false
        )
        #expect(cmd == nil)
    }

    /// ⌘C in folder mode no selection, with text selected = false (redundant but explicit)
    @Test func cmdCInFolderModeNoSelectionFalseReturnsCopyPath() {
        let cmd = SearchKeyCommand.command(
            keyCode: 8, commandModifier: true,
            isFolderMode: true, hasTextSelection: false, shiftModifier: false
        )
        #expect(cmd == .copyPath(quoted: false))
    }
}

// MARK: - Original command() API still works (backward compat)

@Suite("SearchKeyCommand backward compat")
struct SearchKeyCommandBackwardCompatTests {
    @Test func upArrowViaSimpleAPI() {
        let cmd = SearchKeyCommand.command(keyCode: 126, commandModifier: false)
        #expect(cmd == .moveUp)
    }

    @Test func escapeViaSimpleAPI() {
        let cmd = SearchKeyCommand.command(keyCode: 53, commandModifier: false)
        #expect(cmd == .cancel)
    }

    @Test func returnViaSimpleAPI() {
        let cmd = SearchKeyCommand.command(keyCode: 36, commandModifier: false)
        #expect(cmd == .confirm(withCommand: false))
    }

    /// Simple API uses isFolderMode=false, so ⌘C returns nil
    @Test func cmdCViaSimpleAPIReturnsNil() {
        let cmd = SearchKeyCommand.command(keyCode: 8, commandModifier: true)
        #expect(cmd == nil)
    }
}
