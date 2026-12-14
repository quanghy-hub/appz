import AppKit
import AppzClipboard
import SwiftUI
import XCTest

@MainActor
final class ClipboardPanelAppKitPreviewTests: XCTestCase {
    private var ownerWindowA: NSWindow!
    private var ownerWindowB: NSWindow!

    override func setUp() {
        super.setUp()
        ownerWindowA = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 300, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        ownerWindowB = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 300, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
    }

    override func tearDown() {
        ClipboardPreviewPresenter.shared.panel?.orderOut(nil)
        ownerWindowA.orderOut(nil)
        ownerWindowB.orderOut(nil)
        ownerWindowA = nil
        ownerWindowB = nil
        super.tearDown()
    }

    private func makeBitmapImage(width: Int = 20, height: Int = 20) -> NSImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }

    func testClipboardPreviewPanelPropertiesAndHierarchy() {
        let panel = ClipboardPreviewPanel()
        XCTAssertTrue(panel.canBecomeMain)
        XCTAssertEqual(panel.minSize, NSSize(width: 360, height: 220))
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
    }

    func testClipboardPreviewPresenterShowTextAndOrderOut() {
        let presenter = ClipboardPreviewPresenter.shared
        var closed = false

        presenter.show(text: "Sample text preview", owner: ownerWindowA) {
            closed = true
        }

        XCTAssertTrue(presenter.panel?.isVisible == true)
        XCTAssertEqual(presenter.panel?.ownerWindow, ownerWindowA)

        presenter.panel?.orderOut(nil)
        XCTAssertFalse(presenter.panel?.isVisible == true)
        XCTAssertTrue(closed)
        XCTAssertNil(presenter.panel?.ownerWindow)
    }

    func testClipboardPreviewPresenterSwitchOwner() {
        let presenter = ClipboardPreviewPresenter.shared

        presenter.show(text: "Preview 1", owner: ownerWindowA, onClose: {})
        XCTAssertEqual(presenter.panel?.ownerWindow, ownerWindowA)

        presenter.show(text: "Preview 2", owner: ownerWindowB, onClose: {})
        XCTAssertEqual(presenter.panel?.ownerWindow, ownerWindowB)

        presenter.panel?.closePreview()
        XCTAssertFalse(presenter.panel?.isVisible == true)
    }

    func testClipboardPreviewPresenterShowImage() {
        let presenter = ClipboardPreviewPresenter.shared
        let image = NSImage(size: NSSize(width: 50, height: 50))
        var closed = false

        presenter.show(image: image, title: "Image Title", owner: ownerWindowA) {
            closed = true
        }

        XCTAssertTrue(presenter.panel?.isVisible == true)
        presenter.panel?.closePreview()
        XCTAssertFalse(presenter.panel?.isVisible == true)
        XCTAssertTrue(closed)
    }

    func testClipboardPreviewPanelViewCopyText() {
        let pboard = NSPasteboard.appGeneral
        pboard.clearContents()

        let view = ClipboardPreviewPanelView(content: .text("Copied from preview"), closeAction: {})
        view.copyContent()

        XCTAssertEqual(pboard.string(forType: .string), "Copied from preview")
    }

    func testClipboardPreviewPanelViewCopyImage() {
        let pboard = NSPasteboard.appGeneral
        pboard.clearContents()

        // Use an NSImage with an actual bitmap representation so writeObjects can serialize it.
        let image = makeBitmapImage()
        let view = ClipboardPreviewPanelView(content: .image(image, "Preview Image"), closeAction: {})
        view.copyContent()

        let objects = pboard.readObjects(forClasses: [NSImage.self], options: nil)
        XCTAssertNotNil(objects?.first as? NSImage)
    }

    func testBorderlessPreviewTextViewCoordinatorTextDidChange() {
        var boundText = "Initial"
        let binding = Binding(get: { boundText }, set: { boundText = $0 })
        let coordinator = BorderlessPreviewTextView.Coordinator(text: binding)

        let textView = NSTextView()
        textView.string = "Updated by user typing"
        let notification = Notification(name: NSText.didChangeNotification, object: textView, userInfo: nil)

        coordinator.textDidChange(notification)
        XCTAssertEqual(boundText, "Updated by user typing")
    }
}
