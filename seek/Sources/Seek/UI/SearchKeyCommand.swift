import Foundation

/// Named key-code constants used by the search panel key handler.
enum SearchKeyCommand: Equatable {
    case moveUp
    case moveDown
    case confirm(withCommand: Bool)
    case copyPath(quoted: Bool)
    case cancel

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
    static func command(
        keyCode: UInt16,
        commandModifier: Bool,
        shiftModifier: Bool = false
    ) -> SearchKeyCommand? {
        switch keyCode {
        case KeyCode.upArrow:
            .moveUp
        case KeyCode.downArrow:
            .moveDown
        case KeyCode.returnKey, KeyCode.keypadEnter:
            .confirm(withCommand: commandModifier)
        case KeyCode.cKey where commandModifier:
            .copyPath(quoted: shiftModifier)
        case KeyCode.escape:
            .cancel
        default:
            nil
        }
    }
}
