import Foundation

/// Named key-code constants used by the search panel key handler.
enum SearchKeyCommand: Equatable {
    case moveUp
    case moveDown
    case confirm(withCommand: Bool)
    case cancel
    case copyPath(quoted: Bool)

    /// Raw macOS virtual key codes.
    enum KeyCode {
        static let upArrow: UInt16 = 126
        static let downArrow: UInt16 = 125
        static let returnKey: UInt16 = 36
        static let keypadEnter: UInt16 = 76
        static let escape: UInt16 = 53
        static let cKey: UInt16 = 8
    }

    /// Returns the command for a given key code and modifier state, or `nil` for
    /// unrecognised keys. Behaviour is identical to the original `handleKey` switch.
    static func command(keyCode: UInt16, commandModifier: Bool) -> SearchKeyCommand? {
        command(
            keyCode: keyCode,
            commandModifier: commandModifier,
            isFolderMode: false,
            hasTextSelection: false
        )
    }

    /// Extended variant used by `SearchPanelController`: includes folder-mode context
    /// so that ⌘C / ⌘⇧C can be intercepted only when appropriate.
    static func command(
        keyCode: UInt16,
        commandModifier: Bool,
        isFolderMode: Bool,
        hasTextSelection: Bool,
        shiftModifier: Bool = false
    ) -> SearchKeyCommand? {
        // ⌘C / ⌘⇧C → copyPath only in folder mode with no text selection
        if commandModifier, keyCode == KeyCode.cKey {
            if isFolderMode, !hasTextSelection {
                return .copyPath(quoted: shiftModifier)
            }
            // Otherwise let the field handle its normal copy
            return nil
        }

        switch keyCode {
        case KeyCode.upArrow:
            return .moveUp
        case KeyCode.downArrow:
            return .moveDown
        case KeyCode.returnKey, KeyCode.keypadEnter:
            return .confirm(withCommand: commandModifier)
        case KeyCode.escape:
            return .cancel
        default:
            return nil
        }
    }
}
