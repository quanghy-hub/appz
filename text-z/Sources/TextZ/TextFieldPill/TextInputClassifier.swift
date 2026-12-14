import Foundation

/// Pure classification of an accessibility element as an editable text input.
///
/// No AX calls live here: the caller reads the role/subrole attributes and the
/// settable flags and passes them in, so the rules stay unit-testable without a
/// live accessibility tree.
enum TextInputClassifier {
    static let secureTextFieldSubrole = "AXSecureTextFieldSubrole"

    static let textInputRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField"
    ]

    static func isTextInput(
        role: String,
        subrole: String?,
        hasSettableValue: Bool,
        hasSettableSelectedTextRange: Bool
    ) -> Bool {
        // Password fields must never show the pill, whatever their role says.
        if subrole == secureTextFieldSubrole {
            return false
        }
        // Fail closed on AXTextField when the subrole is unreadable: a secure
        // field whose subrole cannot be read must never show the pill.
        // AXTextArea/AXComboBox (web inputs) stay allowed with an unreadable
        // subrole, since Chromium web fields often report none.
        if role == "AXTextField", subrole == nil {
            return false
        }
        if textInputRoles.contains(role) {
            // Role match alone is not enough: the element must be editable
            // via a settable value or a settable selected-text range.
            return hasSettableValue || hasSettableSelectedTextRange
        }
        // Unknown/custom roles (rich-text editors, web content, …) count as
        // text inputs only when the element is genuinely editable by both
        // value and caret range.
        return hasSettableValue && hasSettableSelectedTextRange
    }
}
