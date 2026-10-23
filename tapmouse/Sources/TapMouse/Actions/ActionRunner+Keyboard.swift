import AppKit
import ApplicationServices
import AppzPermissions
import TapMouseCore

extension ActionRunner {
    func runShortcut(_ shortcut: KeyboardShortcut) {
        if shortcut.isModifierOnly {
            runModifierOnly(shortcut)
            return
        }

        let flags = shortcut.cgEventFlags
        let source = CGEventSource(stateID: .hidSystemState)

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: false)
        else {
            log("ActionRunner could not create CGEvent for shortcut: \(shortcut.displayString)")
            return
        }

        let frontmostAfterActivation = activateLastExternalAppIfTapMouseIsFrontmost(reason: "before posting shortcut")

        keyDown.setIntegerValueField(.eventSourceUserData, value: eventSourceTag)
        keyUp.setIntegerValueField(.eventSourceUserData, value: eventSourceTag)
        keyDown.flags = flags
        keyUp.flags = flags
        let accessibilityTrusted = MacPermissionType.accessibility.isGranted
        log("ActionRunner posting shortcut: \(shortcut.displayString), accessibilityTrusted=\(accessibilityTrusted ? 1 : 0)")
        post(keyDown: keyDown, keyUp: keyUp, shortcut: shortcut, tap: .cgSessionEventTap)

        guard !accessibilityTrusted else {
            return
        }

        log("ActionRunner accessibility not trusted; trying fallback keyboard post paths")
        usleep(12000)
        post(keyDown: keyDown, keyUp: keyUp, shortcut: shortcut, tap: .cghidEventTap)

        if let pid = frontmostAfterActivation?.processIdentifier {
            usleep(12000)
            log("ActionRunner postToPid fallback: pid=\(pid), keyCode=\(shortcut.keyCode), flags=\(flags.rawValue)")
            keyDown.postToPid(pid)
            usleep(8000)
            keyUp.postToPid(pid)
        }
    }

    private func runModifierOnly(_ shortcut: KeyboardShortcut) {
        let flags = shortcut.cgEventFlags
        let source = CGEventSource(stateID: .hidSystemState)

        guard let modifierDown = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: true),
              let modifierUp = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: false)
        else {
            log("ActionRunner could not create modifier event for shortcut: \(shortcut.displayString)")
            return
        }

        let frontmostAfterActivation = activateLastExternalAppIfTapMouseIsFrontmost(reason: "before posting modifier-only shortcut")

        modifierDown.setIntegerValueField(.eventSourceUserData, value: eventSourceTag)
        modifierUp.setIntegerValueField(.eventSourceUserData, value: eventSourceTag)
        modifierDown.type = .flagsChanged
        modifierUp.type = .flagsChanged
        modifierDown.flags = flags
        modifierUp.flags = []

        let accessibilityTrusted = MacPermissionType.accessibility.isGranted
        log("ActionRunner posting modifier-only shortcut: \(shortcut.displayString), accessibilityTrusted=\(accessibilityTrusted ? 1 : 0)")
        modifierDown.post(tap: .cgSessionEventTap)
        usleep(12000)
        modifierUp.post(tap: .cgSessionEventTap)

        guard !accessibilityTrusted else {
            return
        }

        usleep(12000)
        modifierDown.post(tap: .cghidEventTap)
        usleep(12000)
        modifierUp.post(tap: .cghidEventTap)

        if let pid = frontmostAfterActivation?.processIdentifier {
            usleep(12000)
            log("ActionRunner modifier-only postToPid fallback: pid=\(pid), keyCode=\(shortcut.keyCode), flags=\(flags.rawValue)")
            modifierDown.postToPid(pid)
            usleep(12000)
            modifierUp.postToPid(pid)
        }
    }

    private func post(
        keyDown: CGEvent,
        keyUp: CGEvent,
        shortcut _: KeyboardShortcut,
        tap: CGEventTapLocation
    ) {
        keyDown.post(tap: tap)
        usleep(8000)
        keyUp.post(tap: tap)
    }
}

private extension KeyboardShortcut {
    var cgEventFlags: CGEventFlags {
        modifiers.reduce(CGEventFlags()) { flags, modifier in
            var flags = flags
            switch modifier {
            case .command:
                flags.insert(.maskCommand)
            case .control:
                flags.insert(.maskControl)
            case .option:
                flags.insert(.maskAlternate)
            case .shift:
                flags.insert(.maskShift)
            case .function:
                flags.insert(.maskSecondaryFn)
            }
            return flags
        }
    }
}
