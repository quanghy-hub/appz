import AppKit
import AppzClipboard
import XCTest

@MainActor
final class AppActionCoordinatorRoutingTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var storageDir: URL!
    private var pasteboard: NSPasteboard!

    override func setUp() {
        super.setUp()
        suiteName = "test.coord.routing.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        storageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        pasteboard = NSPasteboard(name: .init("test-\(UUID().uuidString)"))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: storageDir)
        pasteboard.releaseGlobally()
        super.tearDown()
    }

    // MARK: - runSearchSelection

    func testRunSearchSelectionWithNilSelectionBeeps() async {
        let counter = Counter()
        let deps = makeDeps(captureSelection: { nil }, beep: { counter.increment() })
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runSearchSelection().value
        XCTAssertEqual(counter.value, 1)
    }

    func testRunSearchSelectionWithEmptyTextBeeps() async {
        let counter = Counter()
        let selection = CapturedSelection(kind: .text("   "), sourceProcessIdentifier: nil)
        let deps = makeDeps(captureSelection: { selection }, beep: { counter.increment() })
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runSearchSelection().value
        XCTAssertEqual(counter.value, 1)
    }

    func testRunSearchSelectionWithValidTextOpensURL() async {
        let counter = Counter()
        let collector = URLCollector()
        let selection = CapturedSelection(kind: .text("swift concurrency"), sourceProcessIdentifier: nil)
        let deps = makeDeps(
            captureSelection: { selection },
            beep: { counter.increment() },
            openURL: { url in collector.append(url) }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runSearchSelection().value
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(collector.urls.count, 1)
        let urlString = collector.urls[0].absoluteString
        XCTAssertTrue(urlString.contains("google.com/search"))
    }

    // MARK: - runClipzCapture

    func testRunClipzCaptureWithNilResultCompletes() async {
        let deps = makeDeps(captureRegionContent: { nil })
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runClipzCapture().value
        XCTAssertNil(pasteboard.string(forType: .string))
        XCTAssertTrue(fixture.historyStore.items.isEmpty)
    }

    func testRunClipzCaptureWithImageWritesToHistory() async {
        let fakeImage = NSImage(size: NSSize(width: 1, height: 1))
        // Provide real PNG data so ClipboardHistoryStore.addImage does not early-exit
        let pngData = makeSinglePixelPNG()
        let deps = makeDeps(captureRegionContent: { (image: fakeImage, data: pngData) })
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runClipzCapture().value
        XCTAssertFalse(fixture.historyStore.items.isEmpty)
    }

    // MARK: - runClipzWindowCapture

    func testRunClipzWindowCaptureWithNilResultCompletes() async {
        let deps = makeDeps(captureWindowContent: { nil })
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runClipzWindowCapture().value
        XCTAssertTrue(fixture.historyStore.items.isEmpty)
    }

    func testRunClipzWindowCaptureWithImageWritesToHistory() async {
        let fakeImage = NSImage(size: NSSize(width: 1, height: 1))
        let pngData = makeSinglePixelPNG()
        let deps = makeDeps(captureWindowContent: { (image: fakeImage, data: pngData) })
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runClipzWindowCapture().value
        XCTAssertFalse(fixture.historyStore.items.isEmpty)
    }

}
