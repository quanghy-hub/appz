import AppKit
@testable import TranslatZ
import XCTest

@MainActor
final class ClipboardPanelScrollViewChromeTests: XCTestCase {
    func testFindsAndConfiguresScrollViewWhenEnclosingScrollViewIsNil() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let parentView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        scrollView.drawsBackground = true

        let backgroundContainer = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        let chromeView = ClipZScrollViewChromeNSView(frame: .zero)
        backgroundContainer.addSubview(chromeView)

        parentView.addSubview(scrollView)
        parentView.addSubview(backgroundContainer)
        window.contentView = parentView

        // Verify that enclosingScrollView is indeed nil in background container setup
        XCTAssertNil(chromeView.enclosingScrollView, "enclosingScrollView is nil for background views")

        // viewDidMoveToWindow already triggered configuration once added to window
        XCTAssertTrue(chromeView.isConfigured)
        XCTAssertFalse(scrollView.drawsBackground)
        XCTAssertEqual(scrollView.scrollerStyle, .overlay)
        XCTAssertTrue(scrollView.autohidesScrollers)

        // Calling again should not reconfigure (flag prevents it)
        XCTAssertFalse(chromeView.configureOnceIfNeeded())
    }

    func testDoesNotConfigureWhenNotInWindow() {
        let parentView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        let chromeView = ClipZScrollViewChromeNSView(frame: .zero)
        parentView.addSubview(scrollView)
        parentView.addSubview(chromeView)

        XCTAssertFalse(chromeView.configureOnceIfNeeded())
        XCTAssertFalse(chromeView.isConfigured)
    }
}
