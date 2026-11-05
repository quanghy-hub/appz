import AppKit
@testable import TranslatZ
import XCTest

// MARK: - Helpers

private enum FakeOCRError: Error { case failed }

/// Thread-safe counter for use inside @Sendable closures.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0
    var value: Int {
        lock.withLock { _value }
    }

    func increment() {
        lock.withLock { _value += 1 }
    }
}

/// Creates a minimal 1x1 red PNG so ClipboardHistoryStore.addImage does not early-exit.
private func makeSinglePixelPNG() -> Data {
    let size = CGSize(width: 1, height: 1)
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.red.setFill()
    NSRect(origin: .zero, size: size).fill()
    image.unlockFocus()
    guard let tiff = image.tiffRepresentation,
          let bitmapRep = NSBitmapImageRep(data: tiff),
          let png = bitmapRep.representation(using: .png, properties: [:])
    else {
        return Data(repeating: 0, count: 8)
    }
    return png
}

/// Collects URLs opened during a test.
private final class URLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var _urls: [URL] = []
    var urls: [URL] {
        lock.withLock { _urls }
    }

    func append(_ url: URL) {
        lock.withLock { _urls.append(url) }
    }
}

@MainActor
private func makeDeps(
    captureRegionImage: @escaping @Sendable () async -> NSImage? = { NSImage() },
    recognizeText: @escaping @Sendable (NSImage) async throws -> String = { _ in "Hello" },
    captureSelection: @escaping @Sendable () async -> CapturedSelection? = { nil },
    captureRegionContent: @escaping @Sendable () async -> (image: NSImage, data: Data?)? = { nil },
    captureWindowContent: @escaping @Sendable () async -> (image: NSImage, data: Data?)? = { nil },
    beep: @escaping @Sendable () -> Void = {},
    openURL: @escaping @Sendable (URL) -> Void = { _ in }
) -> AppActionCoordinatorDependencies {
    AppActionCoordinatorDependencies(
        captureRegionImage: captureRegionImage,
        recognizeText: recognizeText,
        captureSelection: captureSelection,
        captureRegionContent: captureRegionContent,
        captureWindowContent: captureWindowContent,
        beep: beep,
        openURL: openURL
    )
}

@MainActor
private func makeCoordinator(
    pasteboard: NSPasteboard,
    storageDir: URL,
    defaults: UserDefaults,
    deps: AppActionCoordinatorDependencies
) -> (AppActionCoordinator, ClipboardManager, ClipboardHistoryStore, AppSettings) {
    let backend = InMemorySecretBackend()
    let credStore = TranslationCredentialStore(service: "test.coord.\(UUID().uuidString)", backend: backend)
    let appSettings = AppSettings(defaults: defaults, credentialStore: credStore)
    let clipMgr = ClipboardManager(pasteboard: pasteboard)
    let histStore = ClipboardHistoryStore(storageDirectory: storageDir)
    let txMgr = TranslationManager(defaults: defaults, credentialStore: credStore, engines: [])
    let winMgr = PanelWindowManager(manager: txMgr, appSettings: appSettings)
    let coordinator = AppActionCoordinator(
        manager: txMgr,
        appSettings: appSettings,
        clipboardManager: clipMgr,
        clipboardHistoryStore: histStore,
        windowManager: winMgr,
        dependencies: deps
    )
    return (coordinator, clipMgr, histStore, appSettings)
}

// MARK: - Tests

@MainActor
final class AppActionCoordinatorTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var storageDir: URL!
    private var pasteboard: NSPasteboard!

    override func setUp() {
        super.setUp()
        suiteName = "test.coord.\(UUID().uuidString)"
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

    // MARK: - recognizeRegionText core logic

    func testHoverPathDoesNotWritePasteboardOrHistory() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "Bonjour" }
        )
        let (coordinator, _, histStore, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await coordinator.recognizeRegionText(copyToClipboard: false)
        XCTAssertEqual(result, .text("Bonjour"))
        XCTAssertNil(pasteboard.string(forType: .string))
        XCTAssertTrue(histStore.items.isEmpty)
    }

    func testClipzOCRWritesPasteboardAndHistory() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "World" }
        )
        let (coordinator, _, histStore, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await coordinator.recognizeRegionText(copyToClipboard: true)
        XCTAssertEqual(result, .text("World"))
        XCTAssertEqual(pasteboard.string(forType: .string), "World")
        XCTAssertFalse(histStore.items.isEmpty)
    }

    func testClipzOCRSkipsHistoryWhenDisabled() async {
        defaults.set(false, forKey: "enableClipboardHistory")
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "NoCopy" }
        )
        let (coordinator, _, histStore, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await coordinator.recognizeRegionText(copyToClipboard: true)
        XCTAssertEqual(result, .text("NoCopy"))
        XCTAssertEqual(pasteboard.string(forType: .string), "NoCopy")
        XCTAssertTrue(histStore.items.isEmpty)
    }

    func testCancelledImageReturnsResultWithNoWrite() async {
        let counter = Counter()
        let deps = makeDeps(captureRegionImage: { nil }, beep: { counter.increment() })
        let (coordinator, _, histStore, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await coordinator.recognizeRegionText(copyToClipboard: true)
        XCTAssertEqual(result, .cancelled)
        XCTAssertEqual(counter.value, 0)
        XCTAssertNil(pasteboard.string(forType: .string))
        XCTAssertTrue(histStore.items.isEmpty)
    }

    func testThrowingOCRReturnsEmpty() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in throw FakeOCRError.failed }
        )
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await coordinator.recognizeRegionText(copyToClipboard: false)
        XCTAssertEqual(result, .empty)
    }

    func testWhitespaceOCRReturnsEmpty() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "   \n  " }
        )
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await coordinator.recognizeRegionText(copyToClipboard: false)
        XCTAssertEqual(result, .empty)
    }

    func testOCRTextIsTrimmedBeforeWrite() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "  Hello World  " }
        )
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await coordinator.recognizeRegionText(copyToClipboard: true)
        XCTAssertEqual(result, .text("Hello World"))
        XCTAssertEqual(pasteboard.string(forType: .string), "Hello World")
    }

    // MARK: - runClipzOCR

    func testRunClipzOCRCancelledNoBeep() async {
        let counter = Counter()
        let deps = makeDeps(captureRegionImage: { nil }, beep: { counter.increment() })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runClipzOCR().value
        XCTAssertEqual(counter.value, 0)
    }

    func testRunClipzOCREmptyTextBeeps() async {
        let counter = Counter()
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "   " },
            beep: { counter.increment() }
        )
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runClipzOCR().value
        XCTAssertEqual(counter.value, 1)
    }

    func testRunClipzOCRThrowingBeeps() async {
        let counter = Counter()
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in throw FakeOCRError.failed },
            beep: { counter.increment() }
        )
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runClipzOCR().value
        XCTAssertEqual(counter.value, 1)
    }

    func testRunClipzOCRValidTextNoBeep() async {
        let counter = Counter()
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "TextOK" },
            beep: { counter.increment() }
        )
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runClipzOCR().value
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(pasteboard.string(forType: .string), "TextOK")
    }

    // MARK: - runHoverTranslate

    func testRunHoverTranslateDoesNotWritePasteboard() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "Hola" }
        )
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runHoverTranslate().value
        XCTAssertNil(pasteboard.string(forType: .string))
    }

    func testRunHoverTranslateCancelledCompletes() async {
        let deps = makeDeps(captureRegionImage: { nil })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runHoverTranslate().value
        XCTAssertNil(pasteboard.string(forType: .string))
    }

    func testRunHoverTranslateEmptyOCRCompletes() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "" }
        )
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runHoverTranslate().value
    }

    func testHoverTranslateActionCancelledDoesNothing() {
        XCTAssertEqual(AppActionCoordinator.hoverTranslateAction(for: .cancelled), .nothing)
        XCTAssertEqual(AppActionCoordinator.hoverTranslateAction(for: .empty), .showEmptyPanel)
        XCTAssertEqual(AppActionCoordinator.hoverTranslateAction(for: .text("Hola")), .translate("Hola"))
    }

    // MARK: - runSelectionTranslate

    func testRunSelectionTranslateWithNilSelectionCompletes() async {
        let deps = makeDeps(captureSelection: { nil })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runSelectionTranslate().value
    }

    func testRunSelectionTranslateWithTextSelectionCompletes() async {
        let selection = CapturedSelection(kind: .text("Translate me"), sourceProcessIdentifier: nil)
        let deps = makeDeps(captureSelection: { selection })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runSelectionTranslate().value
    }

    func testRunSelectionTranslateWithWhitespaceTextCompletes() async {
        let selection = CapturedSelection(kind: .text("   "), sourceProcessIdentifier: nil)
        let deps = makeDeps(captureSelection: { selection })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runSelectionTranslate().value
    }

    // MARK: - runActionPalette

    func testRunActionPaletteWithNilSelectionCompletes() async {
        let deps = makeDeps(captureSelection: { nil })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runActionPalette().value
    }

    func testRunActionPaletteWithSelectionCompletes() async {
        let selection = CapturedSelection(kind: .text("Do something"), sourceProcessIdentifier: nil)
        let deps = makeDeps(captureSelection: { selection })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runActionPalette().value
    }

    // MARK: - runSearchSelection

    func testRunSearchSelectionWithNilSelectionBeeps() async {
        let counter = Counter()
        let deps = makeDeps(captureSelection: { nil }, beep: { counter.increment() })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runSearchSelection().value
        XCTAssertEqual(counter.value, 1)
    }

    func testRunSearchSelectionWithEmptyTextBeeps() async {
        let counter = Counter()
        let selection = CapturedSelection(kind: .text("   "), sourceProcessIdentifier: nil)
        let deps = makeDeps(captureSelection: { selection }, beep: { counter.increment() })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runSearchSelection().value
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
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runSearchSelection().value
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(collector.urls.count, 1)
        let urlString = collector.urls[0].absoluteString
        XCTAssertTrue(urlString.contains("google.com/search"))
    }

    // MARK: - runClipzCapture

    func testRunClipzCaptureWithNilResultCompletes() async {
        let deps = makeDeps(captureRegionContent: { nil })
        let (coordinator, _, histStore, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runClipzCapture().value
        XCTAssertNil(pasteboard.string(forType: .string))
        XCTAssertTrue(histStore.items.isEmpty)
    }

    func testRunClipzCaptureWithImageWritesToHistory() async {
        let fakeImage = NSImage(size: NSSize(width: 1, height: 1))
        // Provide real PNG data so ClipboardHistoryStore.addImage does not early-exit
        let pngData = makeSinglePixelPNG()
        let deps = makeDeps(captureRegionContent: { (image: fakeImage, data: pngData) })
        let (coordinator, _, histStore, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runClipzCapture().value
        XCTAssertFalse(histStore.items.isEmpty)
    }

    // MARK: - runClipzWindowCapture

    func testRunClipzWindowCaptureWithNilResultCompletes() async {
        let deps = makeDeps(captureWindowContent: { nil })
        let (coordinator, _, histStore, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runClipzWindowCapture().value
        XCTAssertTrue(histStore.items.isEmpty)
    }

    func testRunClipzWindowCaptureWithImageWritesToHistory() async {
        let fakeImage = NSImage(size: NSSize(width: 1, height: 1))
        let pngData = makeSinglePixelPNG()
        let deps = makeDeps(captureWindowContent: { (image: fakeImage, data: pngData) })
        let (coordinator, _, histStore, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await coordinator.runClipzWindowCapture().value
        XCTAssertFalse(histStore.items.isEmpty)
    }

    // MARK: - Public wrappers delegate

    func testHandleHoverTranslateDelegates() async {
        let deps = makeDeps(captureRegionImage: { nil })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        coordinator.handleHoverTranslate()
        await Task.yield()
    }

    func testHandleClipzOCRDelegates() async {
        let counter = Counter()
        let deps = makeDeps(captureRegionImage: { nil }, beep: { counter.increment() })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        coordinator.handleClipzOCR()
        await Task.yield()
    }

    func testHandleSelectionTranslateDelegates() async {
        let deps = makeDeps(captureSelection: { nil })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        coordinator.handleSelectionTranslate()
        await Task.yield()
    }

    func testHandleActionPaletteDelegates() async {
        let deps = makeDeps(captureSelection: { nil })
        let (coordinator, _, _, _) = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        coordinator.handleActionPalette()
        await Task.yield()
    }

    // MARK: - RegionOCRResult equatability

    func testRegionOCRResultEquatable() {
        XCTAssertEqual(RegionOCRResult.cancelled, .cancelled)
        XCTAssertEqual(RegionOCRResult.empty, .empty)
        XCTAssertEqual(RegionOCRResult.text("hi"), .text("hi"))
        XCTAssertNotEqual(RegionOCRResult.text("hi"), .text("bye"))
        XCTAssertNotEqual(RegionOCRResult.cancelled, .empty)
        XCTAssertNotEqual(RegionOCRResult.empty, .text("x"))
    }

    // MARK: - Dependencies struct and init

    func testDependenciesStructCanBeCreated() {
        let deps = makeDeps()
        XCTAssertNotNil(deps.captureRegionImage)
        XCTAssertNotNil(deps.captureSelection)
        XCTAssertNotNil(deps.beep)
    }

    func testInitAcceptsManagerParameterWithoutStoring() {
        let backend = InMemorySecretBackend()
        let credStore = TranslationCredentialStore(service: "test.init.\(UUID().uuidString)", backend: backend)
        let appSettings = AppSettings(defaults: defaults, credentialStore: credStore)
        let txMgr = TranslationManager(defaults: defaults, credentialStore: credStore, engines: [])
        let winMgr = PanelWindowManager(manager: txMgr, appSettings: appSettings)
        let clipMgr = ClipboardManager(pasteboard: pasteboard)
        let histStore = ClipboardHistoryStore(storageDirectory: storageDir)

        // Should compile and not crash — live deps are used
        let coordinator = AppActionCoordinator(
            manager: txMgr,
            appSettings: appSettings,
            clipboardManager: clipMgr,
            clipboardHistoryStore: histStore,
            windowManager: winMgr
        )
        XCTAssertNotNil(coordinator.dependencies.beep)
    }
}
