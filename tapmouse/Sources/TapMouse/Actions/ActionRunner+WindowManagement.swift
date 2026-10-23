import AppKit
import ApplicationServices
import TapMouseCore

extension ActionRunner {
    func arrangeFrontWindow(_ arrangement: WindowArrangement) {
        let app = targetApplicationForWindowAction()
        guard let app else {
            log("ActionRunner window arrangement skipped: no target app")
            return
        }

        if app.bundleIdentifier == Bundle.main.bundleIdentifier,
           let target = rememberedExternalApplication()
        {
            target.activate()
            usleep(25000)
        }

        let targetApp = targetApplicationForWindowAction() ?? app
        let appElement = AXUIElementCreateApplication(targetApp.processIdentifier)
        guard let window = focusedWindowElement(for: appElement) else {
            log("ActionRunner window arrangement skipped: no focused window for \(describeApplication(targetApp))")
            return
        }

        guard let currentFrame = frame(of: window) else {
            log("ActionRunner window arrangement skipped: could not read window frame")
            return
        }

        let screenFrame = visibleScreenFrame(for: currentFrame)
        let targetFrame = arrangedFrame(current: currentFrame, screen: screenFrame, arrangement: arrangement)
        setFrame(targetFrame, for: window)
        log("ActionRunner arranged window \(arrangement): frame=\(NSStringFromRect(targetFrame)) target=\(describeApplication(targetApp))")
    }

    func clickFrontmostWindowButton(_ attribute: String) -> Bool {
        guard let targetApp = targetApplicationForWindowAction() else {
            log("ActionRunner AX window button action skipped: no target app")
            return false
        }

        let appElement = AXUIElementCreateApplication(targetApp.processIdentifier)
        guard let window = focusedWindowElement(for: appElement) else {
            log("ActionRunner AX window button action skipped: no focused window for \(describeApplication(targetApp))")
            return false
        }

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
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.bundleIdentifier != Bundle.main.bundleIdentifier
        {
            return frontmost
        }
        if let target = rememberedExternalApplication() {
            return target
        }
        return NSWorkspace.shared.frontmostApplication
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

    private func visibleScreenFrame(for windowFrame: NSRect) -> NSRect {
        let midpoint = NSPoint(x: windowFrame.midX, y: windowFrame.midY)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(midpoint) }) {
            return screen.visibleFrame
        }
        return NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func arrangedFrame(current: NSRect, screen: NSRect, arrangement: WindowArrangement) -> NSRect {
        switch arrangement {
        case .leftHalf:
            NSRect(x: screen.minX, y: screen.minY, width: screen.width / 2, height: screen.height)
        case .rightHalf:
            NSRect(x: screen.midX, y: screen.minY, width: screen.width / 2, height: screen.height)
        case .topHalf:
            NSRect(x: screen.minX, y: screen.midY, width: screen.width, height: screen.height / 2)
        case .bottomHalf:
            NSRect(x: screen.minX, y: screen.minY, width: screen.width, height: screen.height / 2)
        case .maximize:
            screen
        case .center:
            NSRect(
                x: screen.midX - current.width / 2,
                y: screen.midY - current.height / 2,
                width: current.width,
                height: current.height
            ).clamped(to: screen)
        case .resizeLarger:
            resizedFrame(current: current, screen: screen, scale: 1.15)
        case .resizeSmaller:
            resizedFrame(current: current, screen: screen, scale: 0.85)
        }
    }

    private func resizedFrame(current: NSRect, screen: NSRect, scale: CGFloat) -> NSRect {
        let width = min(max(current.width * scale, 320), screen.width)
        let height = min(max(current.height * scale, 220), screen.height)
        return NSRect(
            x: current.midX - width / 2,
            y: current.midY - height / 2,
            width: width,
            height: height
        ).clamped(to: screen)
    }

    private func setFrame(_ frame: NSRect, for window: AXUIElement) {
        var position = CGPoint(x: frame.minX, y: frame.minY)
        var size = CGSize(width: frame.width, height: frame.height)
        if let positionValue = AXValueCreate(.cgPoint, &position) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        }
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        }
    }
}

private extension NSRect {
    func clamped(to bounds: NSRect) -> NSRect {
        var rect = self
        if rect.width > bounds.width {
            rect.size.width = bounds.width
        }
        if rect.height > bounds.height {
            rect.size.height = bounds.height
        }
        rect.origin.x = min(max(rect.minX, bounds.minX), bounds.maxX - rect.width)
        rect.origin.y = min(max(rect.minY, bounds.minY), bounds.maxY - rect.height)
        return rect
    }
}
