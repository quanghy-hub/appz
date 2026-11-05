import ApplicationServices
import Carbon

enum KeyboardShortcutSimulator {
    static func currentLayoutCharacter(for keyCode: CGKeyCode) -> Character? {
        guard let inputSource = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let layoutDataPtr = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData)
        else {
            return nil
        }
        let layoutData = unsafeBitCast(layoutDataPtr, to: CFData.self)
        guard let rawPtr = CFDataGetBytePtr(layoutData) else {
            return nil
        }
        let keyboardLayout = rawPtr.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { $0 }

        var deadKeyState: UInt32 = 0
        let maxStringLength = 4
        var actualStringLength = 0
        var unicodeString = [UniChar](repeating: 0, count: maxStringLength)

        let status = UCKeyTranslate(
            keyboardLayout,
            keyCode,
            UInt16(kUCKeyActionDown),
            0,
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            maxStringLength,
            &actualStringLength,
            &unicodeString
        )

        guard status == noErr, actualStringLength > 0 else {
            return nil
        }
        let string = String(utf16CodeUnits: unicodeString, count: actualStringLength)
        return string.first
    }

    static func resolveKeyCode(
        for targetCharacter: Character,
        fallback: CGKeyCode,
        translate: (CGKeyCode) -> Character? = currentLayoutCharacter
    ) -> CGKeyCode {
        let targetLower = Character(targetCharacter.lowercased())
        for keyCode: CGKeyCode in 0 ..< 128 {
            if let char = translate(keyCode), Character(char.lowercased()) == targetLower {
                return keyCode
            }
        }
        return fallback
    }

    static func copyKeyCode(translate: (CGKeyCode) -> Character? = currentLayoutCharacter) -> CGKeyCode {
        resolveKeyCode(for: "c", fallback: 8, translate: translate)
    }

    static func pasteKeyCode(translate: (CGKeyCode) -> Character? = currentLayoutCharacter) -> CGKeyCode {
        resolveKeyCode(for: "v", fallback: 9, translate: translate)
    }

    static func copy(post: ((CGEvent, CGEventTapLocation) -> Void)? = nil) {
        simulate(keyCode: copyKeyCode(), post: post)
    }

    static func paste(post: ((CGEvent, CGEventTapLocation) -> Void)? = nil) {
        simulate(keyCode: pasteKeyCode(), post: post)
    }

    static func movePaste(post: ((CGEvent, CGEventTapLocation) -> Void)? = nil) {
        let modifiers = CGEventFlags(
            rawValue: CGEventFlags.maskCommand.rawValue | CGEventFlags.maskAlternate.rawValue
        )
        simulate(keyCode: pasteKeyCode(), modifiers: modifiers, post: post)
    }

    private static func simulate(
        keyCode: CGKeyCode,
        modifiers: CGEventFlags = .maskCommand,
        post: ((CGEvent, CGEventTapLocation) -> Void)? = nil
    ) {
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )

        let eventSourceFlags = CGEventFlags(rawValue: 0x000008)
        let shortcutFlags = CGEventFlags(rawValue: modifiers.rawValue | eventSourceFlags.rawValue)

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)

        for item in [keyDown, keyUp] {
            item?.flags = shortcutFlags
            if let item {
                if let post {
                    post(item, .cgSessionEventTap)
                } else {
                    item.post(tap: .cgSessionEventTap)
                }
            }
        }
    }
}
