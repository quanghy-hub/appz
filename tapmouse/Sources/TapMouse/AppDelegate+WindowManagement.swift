import AppKit
import TapMouseCore

extension AppDelegate {
    @objc func arrangeSettingsLeft() {
        arrangeSettingsWindow(.leftHalf)
    }

    @objc func arrangeSettingsRight() {
        arrangeSettingsWindow(.rightHalf)
    }

    @objc func arrangeSettingsTop() {
        arrangeSettingsWindow(.topHalf)
    }

    @objc func arrangeSettingsBottom() {
        arrangeSettingsWindow(.bottomHalf)
    }

    @objc func arrangeSettingsMaximize() {
        arrangeSettingsWindow(.maximize)
    }

    @objc func arrangeSettingsCenter() {
        arrangeSettingsWindow(.center)
    }

    @objc func arrangeSettingsLarger() {
        arrangeSettingsWindow(.resizeLarger)
    }

    @objc func arrangeSettingsSmaller() {
        arrangeSettingsWindow(.resizeSmaller)
    }

    private func arrangeSettingsWindow(_ arrangement: WindowArrangement) {
        guard let window = settingsWindowForCommand() else {
            return
        }
        let screenFrame = window.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        window.setFrame(settingsFrame(current: window.frame, screen: screenFrame, arrangement: arrangement), display: true, animate: true)
    }

    private func settingsFrame(current: NSRect, screen: NSRect, arrangement: WindowArrangement) -> NSRect {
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
            ).clampedToSettingsScreen(screen)
        case .resizeLarger:
            resizedSettingsFrame(current: current, screen: screen, scale: 1.15)
        case .resizeSmaller:
            resizedSettingsFrame(current: current, screen: screen, scale: 0.85)
        }
    }

    private func resizedSettingsFrame(current: NSRect, screen: NSRect, scale: CGFloat) -> NSRect {
        let windowMinSize = settingsWindowController?.window?.minSize ?? AppDelegateHelpers.defaultMinimumSettingsSize
        return AppDelegateHelpers.resizedSettingsFrame(
            current: current,
            screen: screen,
            scale: scale,
            minimumSize: windowMinSize
        )
    }
}

extension NSRect {
    func clampedToSettingsScreen(_ bounds: NSRect) -> NSRect {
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
