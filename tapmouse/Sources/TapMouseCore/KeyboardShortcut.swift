import Foundation

public enum KeyModifier: String, CaseIterable, Codable, Hashable, Sendable {
    case command
    case control
    case option
    case shift
    case function

    public var displayName: String {
        TapMouseStrings.KeyModifiers.displayName(self)
    }
}

public struct KeyboardShortcut: Codable, Hashable, Sendable {
    public var modifiers: [KeyModifier]
    public var keyCode: UInt16
    public var keyLabel: String

    public init(modifiers: [KeyModifier], keyCode: UInt16, keyLabel: String) {
        self.modifiers = KeyboardShortcut.orderedUnique(
            KeyboardShortcut.modifiersIncludingFunctionIfNeeded(
                modifiers,
                keyCode: keyCode,
                keyLabel: keyLabel
            )
        )
        self.keyCode = keyCode
        self.keyLabel = keyLabel
    }

    private enum CodingKeys: String, CodingKey {
        case modifiers
        case keyCode
        case keyLabel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Modifier lạ bị bỏ riêng lẻ (giữ các modifier còn lại); keyCode/keyLabel lạ → default.
        try self.init(
            modifiers: container.decodeLossyArray(KeyModifier.self, forKey: .modifiers, decoder: decoder) ?? [],
            keyCode: container.decodeLossy(UInt16.self, forKey: .keyCode, from: decoder, fallback: 0),
            keyLabel: container.decodeLossy(String.self, forKey: .keyLabel, from: decoder, fallback: "")
        )
    }

    public var displayString: String {
        let parts = modifiers.map(\.displayName) + (keyLabel.isEmpty ? [] : [keyLabel])
        return parts.joined(separator: " + ")
    }

    public var isModifierOnly: Bool {
        !modifiers.isEmpty && keyLabel.isEmpty
    }

    private static func orderedUnique(_ modifiers: [KeyModifier]) -> [KeyModifier] {
        let preferredOrder: [KeyModifier] = [.command, .control, .option, .shift, .function]
        let set = Set(modifiers)
        return preferredOrder.filter { set.contains($0) }
    }

    private static func modifiersIncludingFunctionIfNeeded(
        _ modifiers: [KeyModifier],
        keyCode: UInt16,
        keyLabel: String
    ) -> [KeyModifier] {
        guard isArrowNavigationKey(keyCode: keyCode, keyLabel: keyLabel) else {
            return modifiers
        }

        return modifiers + [.function]
    }

    private static func isArrowNavigationKey(keyCode: UInt16, keyLabel: String) -> Bool {
        if (123 ... 126).contains(keyCode) {
            return true
        }

        switch keyLabel.lowercased() {
        case "up", "down", "left", "right":
            return true
        default:
            return false
        }
    }
}
