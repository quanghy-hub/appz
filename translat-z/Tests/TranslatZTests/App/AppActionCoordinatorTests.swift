import AppKit
import AppzClipboard
import AppzTranslation
import XCTest

// MARK: - Helpers

enum FakeOCRError: Error { case failed }

/// Thread-safe counter for use inside @Sendable closures.
final class Counter: @unchecked Sendable {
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
func makeSinglePixelPNG() -> Data {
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
final class URLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var _urls: [URL] = []
    var urls: [URL] {
        lock.withLock { _urls }
    }

    func append(_ url: URL) {
        lock.withLock { _urls.append(url) }
    }
}

struct CoordinatorFixture {
    let coordinator: AppActionCoordinator
    let clipboardManager: ClipboardManager
    let historyStore: ClipboardHistoryStore
    let appSettings: AppSettings
}

@MainActor
func makeDeps(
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
func makeCoordinator(
    pasteboard: NSPasteboard,
    storageDir: URL,
    defaults: UserDefaults,
    deps: AppActionCoordinatorDependencies
) -> CoordinatorFixture {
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
    return CoordinatorFixture(
        coordinator: coordinator,
        clipboardManager: clipMgr,
        historyStore: histStore,
        appSettings: appSettings
    )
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
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await fixture.coordinator.recognizeRegionText(copyToClipboard: false)
        XCTAssertEqual(result, .text("Bonjour"))
        XCTAssertNil(pasteboard.string(forType: .string))
        XCTAssertTrue(fixture.historyStore.items.isEmpty)
    }

    func testClipzOCRWritesPasteboardAndHistory() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "World" }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await fixture.coordinator.recognizeRegionText(copyToClipboard: true)
        XCTAssertEqual(result, .text("World"))
        XCTAssertEqual(pasteboard.string(forType: .string), "World")
        XCTAssertFalse(fixture.historyStore.items.isEmpty)
    }

    func testClipzOCRSkipsHistoryWhenDisabled() async {
        defaults.set(false, forKey: "enableClipboardHistory")
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "NoCopy" }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await fixture.coordinator.recognizeRegionText(copyToClipboard: true)
        XCTAssertEqual(result, .text("NoCopy"))
        XCTAssertEqual(pasteboard.string(forType: .string), "NoCopy")
        XCTAssertTrue(fixture.historyStore.items.isEmpty)
    }

    func testCancelledImageReturnsResultWithNoWrite() async {
        let counter = Counter()
        let deps = makeDeps(captureRegionImage: { nil }, beep: { counter.increment() })
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await fixture.coordinator.recognizeRegionText(copyToClipboard: true)
        XCTAssertEqual(result, .cancelled)
        XCTAssertEqual(counter.value, 0)
        XCTAssertNil(pasteboard.string(forType: .string))
        XCTAssertTrue(fixture.historyStore.items.isEmpty)
    }

    func testThrowingOCRReturnsEmpty() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in throw FakeOCRError.failed }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await fixture.coordinator.recognizeRegionText(copyToClipboard: false)
        XCTAssertEqual(result, .empty)
    }

    func testWhitespaceOCRReturnsEmpty() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "   \n  " }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await fixture.coordinator.recognizeRegionText(copyToClipboard: false)
        XCTAssertEqual(result, .empty)
    }

    func testOCRTextIsTrimmedBeforeWrite() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "  Hello World  " }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        let result = await fixture.coordinator.recognizeRegionText(copyToClipboard: true)
        XCTAssertEqual(result, .text("Hello World"))
        XCTAssertEqual(pasteboard.string(forType: .string), "Hello World")
    }

    // MARK: - runClipzOCR

    func testRunClipzOCRCancelledNoBeep() async {
        let counter = Counter()
        let deps = makeDeps(captureRegionImage: { nil }, beep: { counter.increment() })
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runClipzOCR().value
        XCTAssertEqual(counter.value, 0)
    }

    func testRunClipzOCREmptyTextBeeps() async {
        let counter = Counter()
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "   " },
            beep: { counter.increment() }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runClipzOCR().value
        XCTAssertEqual(counter.value, 1)
    }

    func testRunClipzOCRThrowingBeeps() async {
        let counter = Counter()
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in throw FakeOCRError.failed },
            beep: { counter.increment() }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runClipzOCR().value
        XCTAssertEqual(counter.value, 1)
    }

    func testRunClipzOCRValidTextNoBeep() async {
        let counter = Counter()
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "TextOK" },
            beep: { counter.increment() }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runClipzOCR().value
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(pasteboard.string(forType: .string), "TextOK")
    }

    // MARK: - runHoverTranslate

    func testRunHoverTranslateDoesNotWritePasteboard() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "Hola" }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runHoverTranslate().value
        XCTAssertNil(pasteboard.string(forType: .string))
    }

    func testRunHoverTranslateCancelledCompletes() async {
        let deps = makeDeps(captureRegionImage: { nil })
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runHoverTranslate().value
        XCTAssertNil(pasteboard.string(forType: .string))
    }

    func testRunHoverTranslateEmptyOCRCompletes() async {
        let deps = makeDeps(
            captureRegionImage: { NSImage() },
            recognizeText: { _ in "" }
        )
        let fixture = makeCoordinator(
            pasteboard: pasteboard, storageDir: storageDir, defaults: defaults, deps: deps
        )
        await fixture.coordinator.runHoverTranslate().value
    }

    func testHoverTranslateActionCancelledDoesNothing() {
        XCTAssertEqual(AppActionCoordinator.hoverTranslateAction(for: .cancelled), .nothing)
        XCTAssertEqual(AppActionCoordinator.hoverTranslateAction(for: .empty), .showEmptyPanel)
        XCTAssertEqual(AppActionCoordinator.hoverTranslateAction(for: .text("Hola")), .translate("Hola"))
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
