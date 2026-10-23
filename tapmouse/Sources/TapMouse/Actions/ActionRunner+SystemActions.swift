import AppKit
import ApplicationServices
import AppzPermissions
import Foundation
import TapMouseCore

extension ActionRunner {
    func postHorizontalScroll(direction: Int32, label: String) {
        let frontmostAfterActivation = activateLastExternalAppIfTapMouseIsFrontmost(reason: "before posting horizontal scroll")
        let accessibilityTrusted = MacPermissionType.accessibility.isGranted
        let eventLocation = currentMouseEventLocation()
        let delta = horizontalScrollDelta(direction: direction)
        log(
            "ActionRunner posting horizontal scroll: \(label), deltaX=\(delta.value), horizontalMode=\(mouseScrollSettings.horizontalScrollMode.rawValue), location=\(eventLocation), target=\(describeApplication(frontmostAfterActivation)), accessibilityTrusted=\(accessibilityTrusted ? 1 : 0)"
        )

        guard let event = makeHorizontalScrollEvent(delta: delta, location: eventLocation, label: label) else {
            return
        }
        event.post(tap: .cgSessionEventTap)

        guard !accessibilityTrusted else {
            return
        }

        usleep(12000)
        log("ActionRunner horizontal scroll fallback tap=cghidEventTap")
        let hidEvent = makeHorizontalScrollEvent(delta: delta, location: eventLocation, label: label)
        hidEvent?.post(tap: .cghidEventTap)

        if let pid = frontmostAfterActivation?.processIdentifier {
            usleep(12000)
            log("ActionRunner horizontal scroll postToPid fallback: pid=\(pid)")
            let hidEvent = makeHorizontalScrollEvent(delta: delta, location: eventLocation, label: label)
            hidEvent?.postToPid(pid)
        }
    }

    private struct HorizontalScrollDelta {
        var value: Int32
        var unit: CGScrollEventUnit
        var isContinuous: Bool
    }

    private func horizontalScrollDelta(direction: Int32) -> HorizontalScrollDelta {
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

    private func makeHorizontalScrollEvent(delta: HorizontalScrollDelta, location: CGPoint, label: String) -> CGEvent? {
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
        CGEvent(source: nil)?.location ?? .zero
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
        evDown?.cgEvent?.post(tap: CGEventTapLocation.cghidEventTap)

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
        evUp?.cgEvent?.post(tap: CGEventTapLocation.cghidEventTap)
        log("ActionRunner posted media key: \(key)")
    }

    func runAppleScript(_ script: String, label: String) {
        log("ActionRunner running AppleScript: \(label)")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        try? process.run()
    }

    func openSystemApplication(path: String, label: String) {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            log("ActionRunner system app missing for \(label): \(path)")
            return
        }
        log("ActionRunner opening system app: \(label)")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func runAppleScriptSystemKeystroke(keyCode: Int, modifiers: [String], label: String) {
        let modifierList = modifiers.joined(separator: ", ")
        let script = """
        tell application "System Events"
            key code \(keyCode) using {\(modifierList)}
        end tell
        """
        log("ActionRunner running system keystroke via System Events: \(label)")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        try? process.run()
    }

    func openURL(_ string: String) {
        guard let url = URL(string: string) else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func openApp(bundleIdentifier: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func runShellCommand(_ command: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        try? process.run()
    }
}
