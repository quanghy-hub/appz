import Testing

/// Pure classification rules for `TextInputClassifier`: no live AX involved.
@Suite("TextInputClassifier")
struct TextInputClassifierTests {
    @Test("Secure text fields never show the pill, whatever the flags say")
    func secureTextFieldIsExcluded() {
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXTextField",
                subrole: "AXSecureTextFieldSubrole",
                hasSettableValue: true,
                hasSettableSelectedTextRange: true
            ) == false
        )
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXTextArea",
                subrole: "AXSecureTextFieldSubrole",
                hasSettableValue: true,
                hasSettableSelectedTextRange: true
            ) == false
        )
    }

    /// Intentional change (audit fix 12): role matches now require a settable
    /// value or selected-text range, and AXTextField with an unreadable
    /// subrole fails closed. AXTextArea/AXComboBox with an unreadable subrole
    /// stay allowed provided they are settable (web inputs).
    @Test("Known text roles require a settable flag; AXTextField fails closed on unreadable subrole")
    func knownTextRolesAreTextInputs() {
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXTextArea",
                subrole: nil,
                hasSettableValue: true,
                hasSettableSelectedTextRange: false
            ) == true
        )
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXComboBox",
                subrole: nil,
                hasSettableValue: false,
                hasSettableSelectedTextRange: true
            ) == true
        )
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXTextArea",
                subrole: nil,
                hasSettableValue: false,
                hasSettableSelectedTextRange: false
            ) == false
        )
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXTextField",
                subrole: nil,
                hasSettableValue: true,
                hasSettableSelectedTextRange: true
            ) == false
        )
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXTextField",
                subrole: "AXTextFieldSubrole",
                hasSettableValue: true,
                hasSettableSelectedTextRange: false
            ) == true
        )
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXSearchField",
                subrole: "AXSearchFieldSubrole",
                hasSettableValue: false,
                hasSettableSelectedTextRange: false
            ) == false
        )
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXSearchField",
                subrole: "AXSearchFieldSubrole",
                hasSettableValue: true,
                hasSettableSelectedTextRange: false
            ) == true
        )
    }

    @Test("Unknown roles need BOTH settable flags to count as text inputs")
    func unknownRoleNeedsBothFlags() {
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXButton",
                subrole: nil,
                hasSettableValue: true,
                hasSettableSelectedTextRange: true
            ) == true
        )
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXButton",
                subrole: nil,
                hasSettableValue: true,
                hasSettableSelectedTextRange: false
            ) == false
        )
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXButton",
                subrole: nil,
                hasSettableValue: false,
                hasSettableSelectedTextRange: true
            ) == false
        )
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXButton",
                subrole: nil,
                hasSettableValue: false,
                hasSettableSelectedTextRange: false
            ) == false
        )
    }

    @Test("Static text is not a text input")
    func staticTextIsExcluded() {
        #expect(
            TextInputClassifier.isTextInput(
                role: "AXStaticText",
                subrole: nil,
                hasSettableValue: false,
                hasSettableSelectedTextRange: false
            ) == false
        )
    }
}
