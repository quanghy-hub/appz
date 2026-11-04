import Foundation

/// macOS Carbon / HIToolbox virtual key codes (from <Carbon/HIToolbox/Events.h>)
enum VirtualKeyCode {
    /// kVK_ANSI_D (0x02): 'D' key on ANSI keyboard, used for Look Up shortcut (Cmd + Ctrl + D)
    static let ansiD: UInt16 = 2

    /// kVK_Escape (0x35): Escape key, used for Force Quit Applications shortcut (Cmd + Option + Esc)
    static let escape: UInt16 = 53

    /// kVK_ANSI_5 (0x17): '5' key on ANSI keyboard, used for Screenshot Options shortcut (Cmd + Shift + 5)
    static let ansi5: UInt16 = 23

    /// kVK_F5 (0x60): F5 function key, used for Accessibility Shortcuts (Cmd + Option + F5)
    static let f5: UInt16 = 96

    /// kVK_ANSI_W (0x0D): 'W' key on ANSI keyboard, commonly used for Close Window / Tab (Cmd + W)
    static let ansiW: UInt16 = 13

    /// kVK_Tab (0x30): Tab key, used for Next Tab navigation (Ctrl + Tab)
    static let tab: UInt16 = 48

    /// kVK_Space (0x31): Space bar, commonly used for Spotlight (Cmd + Space)
    static let space: UInt16 = 49

    /// kVK_UpArrow (0x7E): Up Arrow cursor key
    static let upArrow: UInt16 = 126

    /// kVK_LeftArrow (0x7B): Left Arrow cursor key
    static let leftArrow: UInt16 = 123
}

func expectEqual<T: Equatable>(
    _ actual: T,
    _ expected: T,
    _ message: String = "",
    file: StaticString = #file,
    line: UInt = #line
) {
    if actual != expected {
        let suffix = message.isEmpty ? "" : " - \(message)"
        preconditionFailure("Expected '\(expected)' but got '\(actual)'\(suffix)", file: file, line: line)
    }
}
