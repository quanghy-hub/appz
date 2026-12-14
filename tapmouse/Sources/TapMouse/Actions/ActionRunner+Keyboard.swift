import AppKit
import ApplicationServices
import AppzHotKey
import AppzPermissions
import TapMouseCore

extension ActionRunner {
    static var canPrivilegedFallbacksWorkWithoutTrust: Bool {
        geteuid() == 0
    }

    func configureAXMessagingTimeout(for element: AXUIElement, timeout: Float = 0.25) {
        AXUIElementSetMessagingTimeout(element, timeout)
    }

    func runShortcut(_ shortcut: AppzShortcut) {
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

        keyDown.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)
        keyUp.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)
        keyDown.flags = flags
        keyUp.flags = flags

        activateLastExternalAppIfTapMouseIsFrontmost(reason: "before posting shortcut") { [weak self] frontmostAfterActivation in
            guard let self else { return }
            let accessibilityTrusted = self.isAccessibilityTrusted()
            self.log("ActionRunner posting shortcut: \(shortcut.displayString), accessibilityTrusted=\(accessibilityTrusted ? 1 : 0)")

            // Post ở HID để app nghe bằng HID tap (Dictation-Z, Karabiner…) cũng thấy,
            // giống phím thật. Inject ở session sẽ nằm dưới các tap đó.
            let target: EventPostTarget = accessibilityTrusted ? .tap(.cghidEventTap) : .tap(PressLedger.syntheticPostTarget)
            self.eventPoster(keyDown, target)

            self.scheduler.schedule(after: 0.008) { [weak self] in
                guard let self else { return }
                self.eventPoster(keyUp, target)
            }

            guard !accessibilityTrusted else {
                return
            }

            guard Self.canPrivilegedFallbacksWorkWithoutTrust else {
                self.log("ActionRunner accessibility not trusted and privileged fallbacks cannot work without trust; skipping fallbacks")
                return
            }

            self.log("ActionRunner accessibility not trusted; trying fallback keyboard post paths non-blocking")
            self.scheduler.schedule(after: 0.020) { [weak self] in
                guard let self else { return }
                self.eventPoster(keyDown, .tap(.cghidEventTap))
            }
            self.scheduler.schedule(after: 0.028) { [weak self] in
                guard let self else { return }
                self.eventPoster(keyUp, .tap(.cghidEventTap))
            }

            if let pid = frontmostAfterActivation?.processIdentifier {
                self.scheduler.schedule(after: 0.040) { [weak self] in
                    guard let self else { return }
                    self.log("ActionRunner postToPid fallback: pid=\(pid), keyCode=\(shortcut.keyCode), flags=\(flags.rawValue)")
                    self.eventPoster(keyDown, .pid(pid))
                }
                self.scheduler.schedule(after: 0.048) { [weak self] in
                    guard let self else { return }
                    self.eventPoster(keyUp, .pid(pid))
                }
            }
        }
    }

    private func runModifierOnly(_ shortcut: AppzShortcut) {
        // `AppzShortcut` sắp modifier theo Control → Option → Shift → Command, khác thứ tự cũ (Command đầu).
        // Ưu tiên Command để giữ nguyên phím vật lý được post như trước khi chuyển sang kiểu dùng chung.
        let primaryModifier = shortcut.modifiers.first { $0 == .command } ?? shortcut.modifiers.first ?? .command
        let keyCode = primaryModifier.resolvedVirtualKeyCode(explicitKeyCode: shortcut.keyCode)
        let source = CGEventSource(stateID: .hidSystemState)

        guard let modifierDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let modifierUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else {
            log("ActionRunner could not create modifier event for shortcut: \(shortcut.displayString)")
            return
        }

        modifierDown.type = .flagsChanged
        modifierUp.type = .flagsChanged
        modifierDown.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)
        modifierUp.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)

        let currentFlags = currentModifierFlags()
        let targetFlags = shortcut.cgEventFlags
        let downFlags = currentFlags.union(targetFlags)
        let upFlags = downFlags.subtracting(targetFlags)

        modifierDown.flags = downFlags
        modifierUp.flags = upFlags

        activateLastExternalAppIfTapMouseIsFrontmost(reason: "before posting modifier-only shortcut") { [weak self] frontmostAfterActivation in
            guard let self else { return }
            let accessibilityTrusted = self.isAccessibilityTrusted()
            self.log("ActionRunner posting modifier-only shortcut: \(shortcut.displayString), accessibilityTrusted=\(accessibilityTrusted ? 1 : 0)")

            let target: EventPostTarget = accessibilityTrusted ? .tap(.cghidEventTap) : .tap(PressLedger.syntheticPostTarget)
            self.eventPoster(modifierDown, target)

            self.scheduler.schedule(after: 0.012) { [weak self] in
                guard let self else { return }
                self.eventPoster(modifierUp, target)
            }

            guard !accessibilityTrusted else {
                return
            }

            guard Self.canPrivilegedFallbacksWorkWithoutTrust else {
                self.log("ActionRunner accessibility not trusted and privileged fallbacks cannot work without trust; skipping modifier fallbacks")
                return
            }

            self.scheduler.schedule(after: 0.024) { [weak self] in
                guard let self else { return }
                self.eventPoster(modifierDown, .tap(.cghidEventTap))
            }
            self.scheduler.schedule(after: 0.036) { [weak self] in
                guard let self else { return }
                self.eventPoster(modifierUp, .tap(.cghidEventTap))
            }

            if let pid = frontmostAfterActivation?.processIdentifier {
                self.scheduler.schedule(after: 0.048) { [weak self] in
                    guard let self else { return }
                    self.log("ActionRunner modifier-only postToPid fallback: pid=\(pid), keyCode=\(keyCode), flags=\(targetFlags.rawValue)")
                    self.eventPoster(modifierDown, .pid(pid))
                }
                self.scheduler.schedule(after: 0.060) { [weak self] in
                    guard let self else { return }
                    self.eventPoster(modifierUp, .pid(pid))
                }
            }
        }
    }
}

private extension AppzKeyModifier {
    func resolvedVirtualKeyCode(explicitKeyCode: UInt16) -> CGKeyCode {
        switch self {
        case .command:
            (explicitKeyCode == 54 || explicitKeyCode == 55) ? explicitKeyCode : 55
        case .shift:
            (explicitKeyCode == 56 || explicitKeyCode == 60) ? explicitKeyCode : 56
        case .option:
            (explicitKeyCode == 58 || explicitKeyCode == 61) ? explicitKeyCode : 58
        case .control:
            (explicitKeyCode == 59 || explicitKeyCode == 62) ? explicitKeyCode : 59
        case .function:
            63
        }
    }
}

private extension AppzShortcut {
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
