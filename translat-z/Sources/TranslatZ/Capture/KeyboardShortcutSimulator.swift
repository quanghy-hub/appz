import ApplicationServices

enum KeyboardShortcutSimulator {
    static func copy() {
        simulate(keyCode: 8)
    }

    static func paste() {
        simulate(keyCode: 9)
    }

    static func movePaste() {
        let modifiers = CGEventFlags(
            rawValue: CGEventFlags.maskCommand.rawValue | CGEventFlags.maskAlternate.rawValue
        )
        simulate(keyCode: 9, modifiers: modifiers)
    }

    private static func simulate(keyCode: CGKeyCode, modifiers: CGEventFlags = .maskCommand) {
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
            item?.post(tap: .cgSessionEventTap)
        }
    }
}
