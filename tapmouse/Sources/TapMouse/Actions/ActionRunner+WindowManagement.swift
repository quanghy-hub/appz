import AppKit
import ApplicationServices
import TapMouseCore

extension ActionRunner {
    func arrangeFrontWindow(_ arrangement: WindowArrangement) {
        activateLastExternalAppIfTapMouseIsFrontmost(reason: "before arranging front window") { [weak self] frontmostAfterActivation in
            guard let self else { return }
            guard let targetApp = self.targetApplicationForWindowAction() ?? frontmostAfterActivation else {
                self.log("ActionRunner window arrangement skipped: no target app")
                return
            }

            if let customArranger = self.onPerformWindowArrangement {
                customArranger(arrangement, targetApp)
                return
            }

            let appElement = AXUIElementCreateApplication(targetApp.processIdentifier)
            self.configureAXMessagingTimeout(for: appElement)
            guard let window = self.focusedWindowElement(for: appElement) else {
                self.log("ActionRunner window arrangement skipped: no focused window for \(self.describeApplication(targetApp))")
                return
            }
            self.configureAXMessagingTimeout(for: window)

            guard let currentAXFrame = self.frame(of: window) else {
                self.log("ActionRunner window arrangement skipped: could not read window frame")
                return
            }

            let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? 900
            let screens = NSScreen.screens.map {
                WindowFrameMath.Screen(frame: $0.frame, visibleFrame: $0.visibleFrame)
            }
            let currentCocoa = WindowFrameMath.axToCocoa(currentAXFrame, primaryScreenHeight: primaryScreenHeight)
            let chosenScreen = WindowFrameMath.bestScreen(forCocoaFrame: currentCocoa, screens: screens)
            let visibleFrame = chosenScreen?.visibleFrame
                ?? NSScreen.main?.visibleFrame
                ?? NSScreen.screens.first?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

            let targetCocoa = WindowFrameMath.arrangedFrame(
                current: currentCocoa,
                visibleFrame: visibleFrame,
                arrangement: arrangement
            )
            let targetAX = WindowFrameMath.cocoaToAx(targetCocoa, primaryScreenHeight: primaryScreenHeight)
            self.setFrame(targetAX, for: window)
            self.log("ActionRunner arranged window \(arrangement): frame=\(NSStringFromRect(targetAX)) target=\(self.describeApplication(targetApp))")
        }
    }

    func clickFrontmostWindowButton(_ attribute: String) -> Bool {
        guard let targetApp = targetApplicationForWindowAction() else {
            log("ActionRunner AX window button action skipped: no target app")
            return false
        }

        let appElement = AXUIElementCreateApplication(targetApp.processIdentifier)
        configureAXMessagingTimeout(for: appElement)
        guard let window = focusedWindowElement(for: appElement) else {
            log("ActionRunner AX window button action skipped: no focused window for \(describeApplication(targetApp))")
            return false
        }
        configureAXMessagingTimeout(for: window)

        var buttonVal: CFTypeRef?
        let errButton = AXUIElementCopyAttributeValue(window, attribute as CFString, &buttonVal)
        guard errButton == .success,
              let buttonVal,
              CFGetTypeID(buttonVal) == AXUIElementGetTypeID()
        else {
            log("ActionRunner AX window button action skipped: no button element for \(attribute)")
            return false
        }
        let buttonRef = unsafeDowncast(buttonVal, to: AXUIElement.self)
        configureAXMessagingTimeout(for: buttonRef)

        let errAction = AXUIElementPerformAction(buttonRef, kAXPressAction as CFString)
        if errAction == .success {
            log("ActionRunner AX window button action executed successfully: \(attribute)")
            return true
        } else {
            log("ActionRunner AX window button action failed with error: \(errAction.rawValue) for \(attribute)")
            return false
        }
    }

    private func targetApplicationForWindowAction() -> NSRunningApplication? {
        if let frontmost = frontmostApplication(),
           frontmost.bundleIdentifier != appBundleIdentifier
        {
            return frontmost
        }
        if let target = rememberedExternalApplication() {
            return target
        }
        return frontmostApplication()
    }

    private func focusedWindowElement(for appElement: AXUIElement) -> AXUIElement? {
        var focusedValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedValue) == .success,
           let focusedValue,
           CFGetTypeID(focusedValue) == AXUIElementGetTypeID()
        {
            return unsafeDowncast(focusedValue, to: AXUIElement.self)
        }

        var windowsValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
           let windows = windowsValue as? [AXUIElement],
           let first = windows.first
        {
            return first
        }
        return nil
    }

    private func frame(of window: AXUIElement) -> NSRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue,
              let sizeValue
        else {
            return nil
        }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID()
        else {
            return nil
        }
        let posValue = unsafeDowncast(positionValue, to: AXValue.self)
        let szValue = unsafeDowncast(sizeValue, to: AXValue.self)
        guard AXValueGetValue(posValue, .cgPoint, &position),
              AXValueGetValue(szValue, .cgSize, &size)
        else {
            return nil
        }
        return NSRect(origin: position, size: size)
    }

    func setFrame(
        _ frame: NSRect,
        for window: AXUIElement,
        attributeSetter: (AXUIElement, CFString, CFTypeRef) -> AXError = { AXUIElementSetAttributeValue($0, $1, $2) }
    ) {
        var position = CGPoint(x: frame.minX, y: frame.minY)
        var size = CGSize(width: frame.width, height: frame.height)
        if let positionValue = AXValueCreate(.cgPoint, &position) {
            _ = attributeSetter(window, kAXPositionAttribute as CFString, positionValue)
        }
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            _ = attributeSetter(window, kAXSizeAttribute as CFString, sizeValue)
        }
        if let positionValue = AXValueCreate(.cgPoint, &position) {
            _ = attributeSetter(window, kAXPositionAttribute as CFString, positionValue)
        }
    }
}
