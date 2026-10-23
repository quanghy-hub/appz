import AppKit

public enum PanelFrameClamping: Sendable {
    public static func visibleFrame(near point: NSPoint, fallbackSize: NSSize = NSSize(width: 800, height: 600)) -> NSRect {
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) {
            return screen.visibleFrame
        }
        if let main = NSScreen.main {
            return main.visibleFrame
        }
        return NSRect(x: 0, y: 0, width: fallbackSize.width, height: fallbackSize.height)
    }

    public static func visibleFrame(for screen: NSScreen?, fallbackSize: NSSize = NSSize(width: 800, height: 600)) -> NSRect {
        screen?.visibleFrame
            ?? NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: fallbackSize.width, height: fallbackSize.height)
    }

    public static func clampedFrame(
        size: NSSize,
        near point: NSPoint,
        ownerFrame: NSRect? = nil,
        childOffset: CGFloat = 4,
        previewOffset: CGFloat = 16
    ) -> NSRect {
        let visible = visibleFrame(near: point)
        var origin: NSPoint
        if let owner = ownerFrame {
            origin = NSPoint(x: owner.maxX + childOffset, y: owner.maxY - size.height)
            if origin.x + size.width > visible.maxX {
                origin.x = owner.minX - size.width - childOffset
            }
            if origin.x < visible.minX {
                origin.x = point.x + previewOffset
                if origin.x + size.width > visible.maxX {
                    origin.x = point.x - size.width - previewOffset
                }
            }
        } else {
            origin = NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2)
        }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)
        return NSRect(origin: origin, size: size)
    }

    public static func clampedFrameForPanel(current: NSRect, proposedSize: NSSize, screen: NSScreen?) -> NSRect {
        let visible = visibleFrame(for: screen)
        var next = NSRect(
            x: current.minX,
            y: current.maxY - proposedSize.height,
            width: proposedSize.width,
            height: proposedSize.height
        )
        if next.maxX > visible.maxX {
            next.origin.x = visible.maxX - next.width
        }
        if next.minX < visible.minX {
            next.origin.x = visible.minX
        }
        if next.minY < visible.minY {
            next.origin.y = visible.minY
        }
        if next.maxY > visible.maxY {
            next.origin.y = visible.maxY - next.height
        }
        return next
    }

    public static func panelFrameNearMouse(
        size: NSSize,
        xOffset: CGFloat = 0,
        yOffset: CGFloat = 0,
        fallbackSize: NSSize = NSSize(width: 800, height: 600)
    ) -> NSRect {
        let mouseLocation = NSEvent.mouseLocation
        let visible = visibleFrame(near: mouseLocation, fallbackSize: fallbackSize)
        let width = min(size.width, visible.width)
        let height = min(size.height, visible.height)
        var x = mouseLocation.x + xOffset
        if x + width > visible.maxX {
            x = mouseLocation.x - width - xOffset
        }
        var y = mouseLocation.y - height - yOffset
        if y < visible.minY {
            y = mouseLocation.y + yOffset
        }
        x = min(max(x, visible.minX), visible.maxX - width)
        y = min(max(y, visible.minY), visible.maxY - height)
        return NSRect(x: x, y: y, width: width, height: height)
    }
}
