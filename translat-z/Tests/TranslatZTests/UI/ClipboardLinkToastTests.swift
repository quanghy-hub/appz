import AppKit
import AppzClipboard
import XCTest

@MainActor
private final class FakeReturnKeyRegistrar: LinkToastReturnKeyRegistering {
    private var nextID: UInt32 = 1
    private(set) var actions: [UInt32: @MainActor () -> Void] = [:]
    private(set) var unregisteredIDs: [UInt32] = []

    func registerReturn(action: @escaping @MainActor () -> Void) -> UInt32? {
        let id = nextID
        nextID += 1
        actions[id] = action
        return id
    }

    func unregisterReturn(_ id: UInt32) {
        unregisteredIDs.append(id)
        actions[id] = nil
    }

    var activeAction: (@MainActor () -> Void)? {
        guard let id = actions.keys.max() else { return nil }
        return actions[id]
    }

    func fire(_ id: UInt32) {
        actions[id]?()
    }
}

@MainActor
private final class ManualAutoHideScheduler: LinkToastAutoHideScheduling {
    final class ScheduledTask: LinkToastAutoHideTask {
        var action: (@MainActor () -> Void)?
        private(set) var isCancelled = false

        func cancel() {
            isCancelled = true
            action = nil
        }

        func fire() {
            guard !isCancelled else { return }
            let action = action
            self.action = nil
            action?()
        }
    }

    private(set) var tasks: [ScheduledTask] = []
    private(set) var intervals: [TimeInterval] = []

    func schedule(after seconds: TimeInterval, action: @escaping @MainActor () -> Void) -> any LinkToastAutoHideTask {
        let task = ScheduledTask()
        task.action = action
        tasks.append(task)
        intervals.append(seconds)
        return task
    }

    var lastTask: ScheduledTask? {
        tasks.last
    }
}

@MainActor
private final class OpenedLinks {
    private(set) var urls: [URL] = []

    func open(_ url: URL) {
        urls.append(url)
    }
}

@MainActor
private struct ToastFixture {
    let controller: ClipboardLinkToastController
    let registrar: FakeReturnKeyRegistrar
    let scheduler: ManualAutoHideScheduler
    let opened: OpenedLinks
}

@MainActor
private func makeFixture() -> ToastFixture {
    let registrar = FakeReturnKeyRegistrar()
    let scheduler = ManualAutoHideScheduler()
    let opened = OpenedLinks()
    let controller = ClipboardLinkToastController(
        opener: { opened.open($0) },
        returnKeyRegistrar: registrar,
        scheduler: scheduler
    )
    return ToastFixture(controller: controller, registrar: registrar, scheduler: scheduler, opened: opened)
}

@MainActor
final class ClipboardLinkToastTests: XCTestCase {
    private let link = URL(string: "https://example.com/path?q=1")!

    // MARK: - Trigger decision

    func testLinkTextTriggersAndTrimsSurroundingWhitespace() {
        let url = ClipboardLinkToastTrigger.linkURL(for: .text("  \n \(link.absoluteString)\t  "))
        XCTAssertEqual(url?.absoluteString, link.absoluteString)
        XCTAssertEqual(ClipboardLinkToastTrigger.linkURL(for: .text("http://example.com"))?.host, "example.com")
    }

    func testNonLinkTextDoesNotTrigger() {
        XCTAssertNil(ClipboardLinkToastTrigger.linkURL(for: .text("")))
        XCTAssertNil(ClipboardLinkToastTrigger.linkURL(for: .text("   ")))
        XCTAssertNil(ClipboardLinkToastTrigger.linkURL(for: .text("just some text")))
        XCTAssertNil(ClipboardLinkToastTrigger.linkURL(for: .text("example.com")))
        XCTAssertNil(ClipboardLinkToastTrigger.linkURL(for: .text("mailto:someone@example.com")))
        XCTAssertNil(ClipboardLinkToastTrigger.linkURL(for: .text("file:///tmp/notes.txt")))
    }

    func testNonTextContentDoesNotTrigger() {
        let image = NSImage(size: NSSize(width: 4, height: 4))
        XCTAssertNil(ClipboardLinkToastTrigger.linkURL(for: .image(image, nil)))
        XCTAssertNil(ClipboardLinkToastTrigger.linkURL(for: .fileURL(link, isDirectory: false)))
    }

    func testDurationConstantIsTenSeconds() {
        XCTAssertEqual(UIConstants.Timing.linkToastDuration, 10)
    }

    // MARK: - Show lifecycle

    func testShowingLinkPresentsPillAndSchedulesTimeout() {
        let f = makeFixture()

        f.controller.handleClipboardChange(.text(link.absoluteString))

        XCTAssertEqual(f.controller.currentURL, link)
        XCTAssertEqual(f.controller.panel?.isVisible, true)
        XCTAssertEqual(f.controller.panel?.frame.size, ClipboardLinkToastPanel.size)
        XCTAssertEqual(f.scheduler.intervals, [UIConstants.Timing.linkToastDuration])
        XCTAssertNotNil(f.controller.returnHotKeyID)
        XCTAssertEqual(f.registrar.actions.count, 1)
    }

    func testPanelNeverBecomesKeyOrMain() throws {
        let f = makeFixture()
        f.controller.handleClipboardChange(.text(link.absoluteString))
        let panel = try XCTUnwrap(f.controller.panel)

        XCTAssertTrue(panel.styleMask.contains(.borderless))
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.isKeyWindow)
    }

    func testClickCatcherAcceptsFirstMouseAndActsLikeButton() {
        let clickView = ClipboardLinkToastClickView()
        XCTAssertTrue(clickView.acceptsFirstMouse(for: nil))
        XCTAssertEqual(clickView.accessibilityRole(), .button)
        clickView.accessibilityText = "Open link"
        XCTAssertEqual(clickView.accessibilityLabel(), "Open link")

        var presses = 0
        clickView.action = { presses += 1 }
        XCTAssertTrue(clickView.accessibilityPerformPress())
        XCTAssertEqual(presses, 1)
    }

    // MARK: - Open paths

    func testClickOpensExactlyOnceAndHides() {
        let f = makeFixture()
        f.controller.handleClipboardChange(.text(link.absoluteString))

        f.controller.panel?.onClick?()
        f.controller.openLink() // a stale second call must be a no-op

        XCTAssertEqual(f.opened.urls, [link])
        XCTAssertEqual(f.controller.panel?.isVisible, false)
        XCTAssertNil(f.controller.currentURL)
        XCTAssertNil(f.controller.returnHotKeyID)
        XCTAssertEqual(f.registrar.unregisteredIDs.count, 1)
    }

    func testReturnOpensExactlyOnceAndHides() throws {
        let f = makeFixture()
        f.controller.handleClipboardChange(.text(link.absoluteString))
        let id = try XCTUnwrap(f.controller.returnHotKeyID)
        let action = try XCTUnwrap(f.registrar.activeAction)

        action()
        f.registrar.fire(id) // action was unregistered; firing again must not reopen

        XCTAssertEqual(f.opened.urls, [link])
        XCTAssertEqual(f.controller.panel?.isVisible, false)
        XCTAssertNil(f.controller.currentURL)
        XCTAssertEqual(f.registrar.unregisteredIDs, [id])
    }

    func testTimeoutHidesAndUnregistersReturn() {
        let f = makeFixture()
        f.controller.handleClipboardChange(.text(link.absoluteString))

        f.scheduler.lastTask?.fire()

        XCTAssertTrue(f.opened.urls.isEmpty, "The timeout must only hide, never open")
        XCTAssertEqual(f.controller.panel?.isVisible, false)
        XCTAssertNil(f.controller.currentURL)
        XCTAssertNil(f.controller.returnHotKeyID)
        XCTAssertEqual(f.registrar.unregisteredIDs.count, 1)
    }

    // MARK: - Replacement and dismissal

    func testNewerLinkReplacesToastAndRestartsTimeout() throws {
        let f = makeFixture()
        let second = try XCTUnwrap(URL(string: "https://swift.org"))

        f.controller.handleClipboardChange(.text(link.absoluteString))
        let firstTask = f.scheduler.lastTask
        f.controller.handleClipboardChange(.text(second.absoluteString))

        XCTAssertEqual(f.controller.currentURL, second)
        XCTAssertEqual(f.scheduler.intervals, [10, 10])
        XCTAssertEqual(firstTask?.isCancelled, true)
        XCTAssertEqual(f.registrar.actions.count, 1, "The old Return shortcut must be replaced, not stacked")
        XCTAssertEqual(f.registrar.unregisteredIDs.count, 1)

        f.scheduler.lastTask?.fire()
        XCTAssertEqual(f.controller.panel?.isVisible, false)
    }

    func testNonLinkClipboardChangeHidesToast() {
        let f = makeFixture()
        f.controller.handleClipboardChange(.text(link.absoluteString))

        f.controller.handleClipboardChange(.text("plain text"))

        XCTAssertNil(f.controller.currentURL)
        XCTAssertEqual(f.controller.panel?.isVisible, false)
        XCTAssertNil(f.controller.returnHotKeyID)
        XCTAssertEqual(f.scheduler.lastTask?.isCancelled, true)
    }

    func testImageClipboardChangeDoesNotShowToast() {
        let f = makeFixture()
        f.controller.handleClipboardChange(.image(NSImage(size: NSSize(width: 2, height: 2)), nil))

        XCTAssertNil(f.controller.currentURL)
        XCTAssertNotEqual(f.controller.panel?.isVisible, true)
        XCTAssertTrue(f.scheduler.intervals.isEmpty)
    }
}
