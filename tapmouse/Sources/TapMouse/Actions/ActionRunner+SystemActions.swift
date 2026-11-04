import AppKit
import ApplicationServices
import AppzPermissions
import Foundation
import TapMouseCore

extension ActionRunner {
    func postHorizontalScroll(direction: Int32, label: String) {
        activateLastExternalAppIfTapMouseIsFrontmost(reason: "before posting horizontal scroll") { [weak self] frontmostAfterActivation in
            guard let self else { return }
            let accessibilityTrusted = self.isAccessibilityTrusted()
            let eventLocation = self.currentMouseEventLocation()
            let delta = self.horizontalScrollDelta(direction: direction)
            self.log(
                "ActionRunner posting horizontal scroll: \(label), deltaX=\(delta.value), horizontalMode=\(self.mouseScrollSettings.horizontalScrollMode.rawValue), location=\(eventLocation), target=\(self.describeApplication(frontmostAfterActivation)), accessibilityTrusted=\(accessibilityTrusted ? 1 : 0)"
            )

            guard let event = self.makeHorizontalScrollEvent(delta: delta, location: eventLocation, label: label) else {
                return
            }
            self.eventPoster(event, .tap(.cgSessionEventTap))

            guard !accessibilityTrusted else {
                return
            }

            guard Self.canPrivilegedFallbacksWorkWithoutTrust else {
                self.log("ActionRunner horizontal scroll fallbacks skipped: accessibility not trusted")
                return
            }

            self.scheduler.schedule(after: 0.012) { [weak self] in
                guard let self else { return }
                self.log("ActionRunner horizontal scroll fallback tap=cghidEventTap")
                if let hidEvent = self.makeHorizontalScrollEvent(delta: delta, location: eventLocation, label: label) {
                    self.eventPoster(hidEvent, .tap(.cghidEventTap))
                }
            }

            if let pid = frontmostAfterActivation?.processIdentifier {
                self.scheduler.schedule(after: 0.024) { [weak self] in
                    guard let self else { return }
                    self.log("ActionRunner horizontal scroll postToPid fallback: pid=\(pid)")
                    if let hidEvent = self.makeHorizontalScrollEvent(delta: delta, location: eventLocation, label: label) {
                        self.eventPoster(hidEvent, .pid(pid))
                    }
                }
            }
        }
    }

    struct HorizontalScrollDelta: Equatable {
        var value: Int32
        var unit: CGScrollEventUnit
        var isContinuous: Bool
    }

    func horizontalScrollDelta(direction: Int32) -> HorizontalScrollDelta {
        switch mouseScrollSettings.horizontalScrollMode {
        case .macOSAccelerated, .pixelSteps:
            HorizontalScrollDelta(
                value: direction * Int32(MouseScrollSettings.clampedPixelCount(mouseScrollSettings.horizontalScrollPixels)),
                unit: .pixel,
                isContinuous: true
            )
        case .lineSteps:
            HorizontalScrollDelta(
                value: direction * Int32(MouseScrollSettings.clampedLineCount(mouseScrollSettings.horizontalScrollLines)),
                unit: .line,
                isContinuous: false
            )
        }
    }

    func makeHorizontalScrollEvent(delta: HorizontalScrollDelta, location: CGPoint, label: String) -> CGEvent? {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(
            scrollWheelEvent2Source: source,
            units: delta.unit,
            wheelCount: 2,
            wheel1: 0,
            wheel2: delta.value,
            wheel3: 0
        ) else {
            log("ActionRunner could not create horizontal scroll event: \(label)")
            return nil
        }

        event.setIntegerValueField(.eventSourceUserData, value: eventSourceTag)
        event.location = location
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: delta.isContinuous ? 0 : Int64(delta.value))
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: 0)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: delta.isContinuous ? Double(delta.value) : 0)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: delta.isContinuous ? Double(delta.value) : 0)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: delta.isContinuous ? 1 : 0)
        event.ioHIDScrollY = 0
        event.ioHIDScrollX = delta.isContinuous ? Double(delta.value) : 0
        return event
    }

    private func currentMouseEventLocation() -> CGPoint {
        if let primaryScreen = NSScreen.screens.first {
            let nsPoint = NSEvent.mouseLocation
            return CGPoint(x: nsPoint.x, y: primaryScreen.frame.height - nsPoint.y)
        }
        return CGEvent(source: nil)?.location ?? .zero
    }

    func postMediaKey(_ key: Int32) {
        let flags = NSEvent.ModifierFlags(rawValue: 0)
        let data1 = (Int(key) << 16) | (0xA << 8)
        let evDown = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        )
        if let cgDown = evDown?.cgEvent {
            cgDown.setIntegerValueField(.eventSourceUserData, value: eventSourceTag)
            eventPoster(cgDown, .tap(.cghidEventTap))
        }

        let data2 = (Int(key) << 16) | (0xB << 8)
        let evUp = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data2,
            data2: -1
        )
        if let cgUp = evUp?.cgEvent {
            cgUp.setIntegerValueField(.eventSourceUserData, value: eventSourceTag)
            eventPoster(cgUp, .tap(.cghidEventTap))
        }
        log("ActionRunner posted media key: \(key)")
    }

    func runAppleScript(_ script: String, label: String) {
        log("ActionRunner running AppleScript: \(label)")
        let launcher = processLauncher
        DispatchQueue.global(qos: .userInitiated).async {
            let url = URL(fileURLWithPath: "/usr/bin/osascript")
            let arguments = ["-e", script]
            let terminationHandler: @Sendable (Process) -> Void = { proc in
                if proc.terminationStatus != 0 {
                    tapMouseLog("ActionRunner AppleScript '\(label)' exited with status \(proc.terminationStatus)")
                }
            }
            do {
                try launcher(url, arguments, terminationHandler)
            } catch {
                tapMouseLog("ActionRunner failed to launch AppleScript '\(label)': \(error.localizedDescription)")
            }
        }
    }

    func openSystemApplication(path: String, label: String) {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            log("ActionRunner system app missing for \(label): \(path)")
            return
        }
        log("ActionRunner opening system app: \(label)")
        appOpener(url)
    }

    func runAppleScriptSystemKeystroke(keyCode: Int, modifiers: [String], label: String) {
        let modifierList = modifiers.joined(separator: ", ")
        let script = """
        tell application "System Events"
            key code \(keyCode) using {\(modifierList)}
        end tell
        """
        log("ActionRunner running system keystroke via System Events: \(label)")
        let launcher = processLauncher
        DispatchQueue.global(qos: .userInitiated).async {
            let url = URL(fileURLWithPath: "/usr/bin/osascript")
            let arguments = ["-e", script]
            let terminationHandler: @Sendable (Process) -> Void = { proc in
                if proc.terminationStatus != 0 {
                    tapMouseLog("ActionRunner system keystroke '\(label)' exited with status \(proc.terminationStatus)")
                }
            }
            do {
                try launcher(url, arguments, terminationHandler)
            } catch {
                tapMouseLog("ActionRunner failed to launch system keystroke '\(label)': \(error.localizedDescription)")
            }
        }
    }

    func openURL(_ string: String) {
        guard let url = URL(string: string) else {
            return
        }
        urlOpener(url)
    }

    func openApp(bundleIdentifier: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return
        }
        appOpener(url)
    }

    func runShellCommand(_ command: String) {
        let launcher = processLauncher
        DispatchQueue.global(qos: .userInitiated).async {
            let url = URL(fileURLWithPath: "/bin/zsh")
            let arguments = ["-lc", command]
            let terminationHandler: @Sendable (Process) -> Void = { proc in
                if proc.terminationStatus != 0 {
                    tapMouseLog("ActionRunner shell command exited with status \(proc.terminationStatus): \(command)")
                }
            }
            do {
                try launcher(url, arguments, terminationHandler)
            } catch {
                tapMouseLog("ActionRunner failed to launch shell command: \(error.localizedDescription) for: \(command)")
            }
        }
    }
}
