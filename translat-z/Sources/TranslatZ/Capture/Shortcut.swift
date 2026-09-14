import Carbon
import Foundation

public struct AppShortcut: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let translateSelection = AppShortcut(keyCode: 2, modifiers: UInt32(optionKey))

    public var displayString: String {
        var parts: [String] = []
        if modifiers & UInt32(cmdKey) != 0 {
            parts.append("⌘")
        }
        if modifiers & UInt32(optionKey) != 0 {
            parts.append("⌥")
        }
        if modifiers & UInt32(controlKey) != 0 {
            parts.append("⌃")
        }
        if modifiers & UInt32(shiftKey) != 0 {
            parts.append("⇧")
        }
        parts.append(Self.keyName(for: keyCode))
        return parts.joined()
    }

    public static func parse(_ rawValue: String) -> AppShortcut? {
        let cleaned = rawValue
            .lowercased()
            .replacingOccurrences(of: "⌘", with: " cmd ")
            .replacingOccurrences(of: "command", with: " cmd ")
            .replacingOccurrences(of: "⌥", with: " option ")
            .replacingOccurrences(of: "alt", with: " option ")
            .replacingOccurrences(of: "⌃", with: " control ")
            .replacingOccurrences(of: "ctrl", with: " control ")
            .replacingOccurrences(of: "⇧", with: " shift ")
            .replacingOccurrences(of: "+", with: " ")

        let tokens = cleaned.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let keyToken = tokens.last,
              let keyCode = keyCode(for: keyToken)
        else {
            return nil
        }

        var modifiers: UInt32 = 0
        for token in tokens.dropLast() {
            switch token {
            case "cmd": modifiers |= UInt32(cmdKey)
            case "option": modifiers |= UInt32(optionKey)
            case "control": modifiers |= UInt32(controlKey)
            case "shift": modifiers |= UInt32(shiftKey)
            default: break
            }
        }

        guard modifiers != 0 else { return nil }
        return AppShortcut(keyCode: keyCode, modifiers: modifiers)
    }

    private static func keyCode(for key: String) -> UInt32? {
        switch key {
        case "a": 0
        case "s": 1
        case "d": 2
        case "f": 3
        case "h": 4
        case "g": 5
        case "z": 6
        case "x": 7
        case "c": 8
        case "v": 9
        case "b": 11
        case "q": 12
        case "w": 13
        case "e": 14
        case "r": 15
        case "y": 16
        case "t": 17
        case "1": 18
        case "2": 19
        case "3": 20
        case "4": 21
        case "6": 22
        case "5": 23
        case "=": 24
        case "9": 25
        case "7": 26
        case "-": 27
        case "8": 28
        case "0": 29
        case "]": 30
        case "o": 31
        case "u": 32
        case "[": 33
        case "i": 34
        case "p": 35
        case "l": 37
        case "j": 38
        case "'": 39
        case "k": 40
        case ";": 41
        case "\\": 42
        case ",": 43
        case "/": 44
        case "n": 45
        case "m": 46
        case ".": 47
        case "`": 50
        case "space": 49
        default: nil
        }
    }

    private static func keyName(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: "A"
        case 1: "S"
        case 2: "D"
        case 3: "F"
        case 4: "H"
        case 5: "G"
        case 6: "Z"
        case 7: "X"
        case 8: "C"
        case 9: "V"
        case 11: "B"
        case 12: "Q"
        case 13: "W"
        case 14: "E"
        case 15: "R"
        case 16: "Y"
        case 17: "T"
        case 18: "1"
        case 19: "2"
        case 20: "3"
        case 21: "4"
        case 22: "6"
        case 23: "5"
        case 24: "="
        case 25: "9"
        case 26: "7"
        case 27: "-"
        case 28: "8"
        case 29: "0"
        case 30: "]"
        case 31: "O"
        case 32: "U"
        case 33: "["
        case 34: "I"
        case 35: "P"
        case 37: "L"
        case 38: "J"
        case 39: "'"
        case 40: "K"
        case 41: ";"
        case 42: "\\"
        case 43: ","
        case 44: "/"
        case 45: "N"
        case 46: "M"
        case 47: "."
        case 49: "Space"
        case 50: "`"
        default: "#\(keyCode)"
        }
    }
}
