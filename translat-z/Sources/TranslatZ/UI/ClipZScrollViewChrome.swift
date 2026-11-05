import AppKit
import SwiftUI

public final class ClipZScrollViewChromeNSView: NSView {
    public private(set) var isConfigured = false

    override public func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            configureOnceIfNeeded()
        }
    }

    @discardableResult
    public func configureOnceIfNeeded() -> Bool {
        guard !isConfigured, window != nil, let scrollView = findScrollView() else { return false }
        Self.applyChrome(to: scrollView)
        isConfigured = true
        return true
    }

    public func findScrollView() -> NSScrollView? {
        var current: NSView? = superview
        while let ancestor = current {
            if let found = Self.findScrollViewRecursively(in: ancestor, excluding: self) {
                return found
            }
            current = ancestor.superview
        }
        return nil
    }

    public static func findScrollViewRecursively(in view: NSView, excluding: NSView? = nil) -> NSScrollView? {
        if let scrollView = view as? NSScrollView {
            return scrollView
        }
        for subview in view.subviews where subview !== excluding {
            if let found = findScrollViewRecursively(in: subview, excluding: excluding) {
                return found
            }
        }
        return nil
    }

    public static func applyChrome(to scrollView: NSScrollView) {
        scrollView.drawsBackground = false
        scrollView.backgroundColor = .clear
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        scrollView.verticalScroller?.scrollerStyle = .overlay
        scrollView.horizontalScroller?.scrollerStyle = .overlay
    }
}

public struct ClipZScrollViewChrome: NSViewRepresentable {
    public init() {}

    public func makeNSView(context _: Context) -> ClipZScrollViewChromeNSView {
        ClipZScrollViewChromeNSView(frame: .zero)
    }

    public func updateNSView(_ nsView: ClipZScrollViewChromeNSView, context _: Context) {
        nsView.configureOnceIfNeeded()
    }
}
