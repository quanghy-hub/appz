import CoreGraphics
import Foundation

public enum WindowFrameMath {
    public struct Screen: Equatable, Sendable {
        public var frame: CGRect
        public var visibleFrame: CGRect

        public init(frame: CGRect, visibleFrame: CGRect) {
            self.frame = frame
            self.visibleFrame = visibleFrame
        }
    }

    /// Converts a rect from Cocoa coordinates (bottom-left origin, Y-up) to AX coordinates (top-left origin, Y-down).
    public static func cocoaToAx(_ cocoaRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: cocoaRect.origin.x,
            y: primaryScreenHeight - cocoaRect.maxY,
            width: cocoaRect.width,
            height: cocoaRect.height
        )
    }

    /// Converts a rect from AX coordinates (top-left origin, Y-down) to Cocoa coordinates (bottom-left origin, Y-up).
    public static func axToCocoa(_ axRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: axRect.origin.x,
            y: primaryScreenHeight - axRect.maxY,
            width: axRect.width,
            height: axRect.height
        )
    }

    /// Selects the screen with the largest intersection area for a Cocoa frame, falling back to the nearest screen by center distance.
    public static func bestScreen(forCocoaFrame cocoaFrame: CGRect, screens: [Screen]) -> Screen? {
        guard !screens.isEmpty else { return nil }

        var bestScreen: Screen?
        var maxArea: CGFloat = 0

        for screen in screens {
            let intersection = cocoaFrame.intersection(screen.frame)
            if !intersection.isNull, !intersection.isEmpty {
                let area = intersection.width * intersection.height
                if area > maxArea {
                    maxArea = area
                    bestScreen = screen
                }
            }
        }

        if let bestScreen, maxArea > 0 {
            return bestScreen
        }

        let center = CGPoint(x: cocoaFrame.midX, y: cocoaFrame.midY)
        return screens.min { s1, s2 in
            let d1 = distanceSquared(from: center, to: CGPoint(x: s1.frame.midX, y: s1.frame.midY))
            let d2 = distanceSquared(from: center, to: CGPoint(x: s2.frame.midX, y: s2.frame.midY))
            return d1 < d2
        }
    }

    /// Selects the screen with the largest intersection area for an AX frame by converting it to Cocoa first.
    public static func bestScreen(forAxFrame axFrame: CGRect, screens: [Screen], primaryScreenHeight: CGFloat) -> Screen? {
        let cocoaFrame = axToCocoa(axFrame, primaryScreenHeight: primaryScreenHeight)
        return bestScreen(forCocoaFrame: cocoaFrame, screens: screens)
    }

    /// Computes the arranged frame in Cocoa coordinates using the target screen's visible frame.
    public static func arrangedFrame(
        current: CGRect,
        visibleFrame: CGRect,
        arrangement: WindowArrangement
    ) -> CGRect {
        switch arrangement {
        case .leftHalf:
            CGRect(x: visibleFrame.minX, y: visibleFrame.minY, width: visibleFrame.width / 2, height: visibleFrame.height)
        case .rightHalf:
            CGRect(x: visibleFrame.midX, y: visibleFrame.minY, width: visibleFrame.width / 2, height: visibleFrame.height)
        case .topHalf:
            CGRect(x: visibleFrame.minX, y: visibleFrame.midY, width: visibleFrame.width, height: visibleFrame.height / 2)
        case .bottomHalf:
            CGRect(x: visibleFrame.minX, y: visibleFrame.minY, width: visibleFrame.width, height: visibleFrame.height / 2)
        case .maximize:
            visibleFrame
        case .center:
            CGRect(
                x: visibleFrame.midX - current.width / 2,
                y: visibleFrame.midY - current.height / 2,
                width: current.width,
                height: current.height
            ).clamped(to: visibleFrame)
        case .resizeLarger:
            resizedFrame(current: current, visibleFrame: visibleFrame, scale: 1.15)
        case .resizeSmaller:
            resizedFrame(current: current, visibleFrame: visibleFrame, scale: 0.85)
        }
    }

    public static func resizedFrame(current: CGRect, visibleFrame: CGRect, scale: CGFloat) -> CGRect {
        let width = min(max(current.width * scale, 320), visibleFrame.width)
        let height = min(max(current.height * scale, 220), visibleFrame.height)
        return CGRect(
            x: current.midX - width / 2,
            y: current.midY - height / 2,
            width: width,
            height: height
        ).clamped(to: visibleFrame)
    }

    private static func distanceSquared(from p1: CGPoint, to p2: CGPoint) -> CGFloat {
        let dx = p1.x - p2.x
        let dy = p1.y - p2.y
        return dx * dx + dy * dy
    }
}

public extension CGRect {
    func clamped(to bounds: CGRect) -> CGRect {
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
