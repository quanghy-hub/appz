import AppKit
import CoreGraphics
import Foundation

/// Pure placement math for the text-field pill (AppKit screen coordinates).
enum CaretPlacement {
    static let defaultGap: CGFloat = 4

    /// Snapshot of the live screen values caret conversion needs, taken once
    /// per `current` access (screens can change between calls, so nothing is
    /// cached across calls).
    struct ScreenMetrics {
        let primaryHeight: CGFloat?
        let backingScaleFactor: CGFloat
        let frames: [CGRect]

        static var current: ScreenMetrics {
            let screens = NSScreen.screens
            return ScreenMetrics(
                primaryHeight: screens.first(where: { $0.frame.origin == .zero })?.frame.height
                    ?? screens.first?.frame.height,
                backingScaleFactor: NSScreen.main?.backingScaleFactor
                    ?? screens.first?.backingScaleFactor
                    ?? 1,
                frames: screens.map(\.frame)
            )
        }

        /// Backing scale of the screen containing `axRect` (converted to
        /// AppKit coordinates), falling back to this snapshot's
        /// `backingScaleFactor` (main screen) when no screen contains it.
        func backingScaleFactor(forAXRect axRect: CGRect) -> CGFloat {
            guard let appKit = appKitRect(fromAXRect: axRect) else { return backingScaleFactor }
            let center = CGPoint(x: appKit.midX, y: appKit.midY)
            return NSScreen.screens.first(where: { $0.frame.contains(center) })?.backingScaleFactor
                ?? backingScaleFactor
        }

        /// AX-to-AppKit conversion using this snapshot's primary height;
        /// nil when there is no primary screen.
        func appKitRect(fromAXRect axRect: CGRect) -> CGRect? {
            guard let primaryHeight else { return nil }
            return CaretPlacement.appKitRect(fromAXRect: axRect, primaryScreenHeight: primaryHeight)
        }
    }

    /// Converts an AX rect (origin at the primary screen's top-left, y growing
    /// downward) into an AppKit rect (origin at the bottom-left, y growing up).
    static func appKitRect(fromAXRect axRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: axRect.origin.x,
            y: primaryScreenHeight - axRect.maxY,
            width: axRect.width,
            height: axRect.height
        )
    }

    /// Pill origin for a caret rect in AppKit coordinates.
    ///
    /// Default: below the caret, pill's right edge aligned to the caret's right
    /// edge, `gap` points apart. When there is not enough room below inside
    /// `visibleFrame`, the pill goes above the caret instead. The result is
    /// always clamped inside `visibleFrame`.
    static func pillOrigin(
        caretRect: CGRect,
        pillSize: CGSize,
        visibleFrame: CGRect,
        gap: CGFloat = defaultGap
    ) -> CGPoint {
        var origin = CGPoint(
            x: caretRect.maxX - pillSize.width,
            y: caretRect.minY - gap - pillSize.height
        )
        if origin.y < visibleFrame.minY {
            origin.y = caretRect.maxY + gap
        }
        return clampedOrigin(origin, size: pillSize, visibleFrame: visibleFrame)
    }

    /// Whether `rect` can plausibly be a caret rect on some screen.
    ///
    /// A zero-size rect (which is what `AXBoundsForRange` returns for an
    /// empty range in many apps) and any rect with non-positive height are
    /// rejected, as is a rect that does not intersect any screen frame
    /// inflated by 64pt on every side. A caret-like rect with zero width
    /// but positive height inside a screen is usable.
    static func isUsable(_ rect: CGRect, screenFrames: [CGRect]) -> Bool {
        if rect.width == 0 && rect.height == 0 { return false }
        if rect.height <= 0 { return false }
        return screenFrames.contains { frame in
            rect.intersects(frame.insetBy(dx: -64, dy: -64))
        }
    }

    /// Whether `rect` is a usable zero-size caret POINT (fallback anchor).
    ///
    /// True iff the rect has zero width and height, its origin lies inside
    /// some screen frame inflated by 64pt, and the origin is not exactly any
    /// (uninflated) screen frame's corner — corners are the converted form
    /// of the bogus `{{0, 0}, {0, 0}}` rect many apps return.
    static func isUsablePoint(_ rect: CGRect, screenFrames: [CGRect]) -> Bool {
        guard rect.width == 0, rect.height == 0 else { return false }
        let isFrameCorner = screenFrames.contains { frame in
            let corners = [
                CGPoint(x: frame.minX, y: frame.minY),
                CGPoint(x: frame.minX, y: frame.maxY),
                CGPoint(x: frame.maxX, y: frame.minY),
                CGPoint(x: frame.maxX, y: frame.maxY),
            ]
            return corners.contains(rect.origin)
        }
        guard !isFrameCorner else { return false }
        return screenFrames.contains { frame in
            frame.insetBy(dx: -64, dy: -64).contains(rect.origin)
        }
    }

    /// First candidate passing `isUsable(_:screenFrames:)`, else (second
    /// pass) first candidate passing `isUsablePoint(_:screenFrames:)`.
    static func firstUsable(_ candidates: [CGRect?], screenFrames: [CGRect]) -> CGRect? {
        for candidate in candidates {
            guard let candidate, isUsable(candidate, screenFrames: screenFrames) else { continue }
            return candidate
        }
        for candidate in candidates {
            guard let candidate, isUsablePoint(candidate, screenFrames: screenFrames) else { continue }
            return candidate
        }
        return nil
    }

    /// Origin and size multiplied by `factor` (for pixel-coordinate AX rects).
    static func scaled(_ rect: CGRect, by factor: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x * factor,
            y: rect.origin.y * factor,
            width: rect.width * factor,
            height: rect.height * factor
        )
    }

    /// Clamps `proposed` origin so a rect of `size` stays inside `visibleFrame`.
    /// If `size` exceeds the frame on an axis, falls back to that axis's min.
    static func clampedOrigin(_ proposed: CGPoint, size: CGSize, visibleFrame: CGRect) -> CGPoint {
        let maxX = visibleFrame.maxX - size.width
        let maxY = visibleFrame.maxY - size.height
        return CGPoint(
            x: maxX < visibleFrame.minX ? visibleFrame.minX : min(max(proposed.x, visibleFrame.minX), maxX),
            y: maxY < visibleFrame.minY ? visibleFrame.minY : min(max(proposed.y, visibleFrame.minY), maxY)
        )
    }
}
