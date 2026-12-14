import AppKit

/// ⌘V trong terminal: clipboard chỉ có ảnh thì đổi thành ⌃V để CLI (claude, pi, opencode) tự đọc ảnh;
/// clipboard có text thì để terminal paste như thường.
enum SmartPasteRule {
    static let terminalBundleIDs: Set<String> = [
        "be.zenjoy.zentty", "com.apple.Terminal",
        "com.googlecode.iterm2", "com.mitchellh.ghostty", "com.github.wez.wezterm"
    ]
    static let keyCodeV: UInt16 = 9

    static func isCommandV(type: NSEvent.EventType, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        type == .keyDown && keyCode == keyCodeV && modifiers.intersection([.command, .control, .option, .shift]) == .command
    }

    static func isTerminal(_ bundleID: String?) -> Bool {
        bundleID.map(terminalBundleIDs.contains) ?? false
    }

    static func shouldSendControlV(clipboardHasText: Bool, clipboardHasImage: Bool) -> Bool {
        !clipboardHasText && clipboardHasImage
    }
}
