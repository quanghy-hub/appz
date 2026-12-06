import AppKit
import AppzClipboard
import Combine
import XCTest

/// Regression tests for AppDelegate bug fixes.
@MainActor
final class AppDelegateRegressionTests: XCTestCase {
    private var cancellables: Set<AnyCancellable> = []

    override func tearDown() {
        cancellables.removeAll()
        super.tearDown()
    }

    // MARK: - Claim 1: clipboardHistoryStore must be nil right after init

    func testClipboardHistoryStoreIsNilAfterInit() {
        let delegate = AppDelegate()
        XCTAssertNil(
            delegate.clipboardHistoryStore,
            "AppDelegate.init must not instantiate ClipboardHistoryStore; it is assigned in applicationDidFinishLaunching"
        )
    }

    // MARK: - Claim 3: URL text parameter is capped at 5000 characters

    func testApplicationOpenURLCapsTextAt5000Characters() throws {
        let delegate = AppDelegate()
        var receivedText: String?
        TranslationPanelNotifier.shared.triggerSubject.sink { req in
            receivedText = req.text
        }.store(in: &cancellables)

        let longText = String(repeating: "a", count: 10000)
        let encoded = longText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? longText
        let url = try XCTUnwrap(URL(string: "translatz://?text=\(encoded)"))
        delegate.application(NSApp, open: [url])

        let result = try XCTUnwrap(receivedText)
        XCTAssertEqual(result.count, 5000, "Text exceeding 5000 chars must be truncated to 5000")
        XCTAssertTrue(result.allSatisfy { $0 == "a" })
    }

    func testApplicationOpenURLPassesThroughShortText() throws {
        let delegate = AppDelegate()
        var receivedText: String?
        TranslationPanelNotifier.shared.triggerSubject.sink { req in
            receivedText = req.text
        }.store(in: &cancellables)

        let shortText = "Hello"
        let url = try XCTUnwrap(URL(string: "translatz://?text=\(shortText)"))
        delegate.application(NSApp, open: [url])

        XCTAssertEqual(receivedText, "Hello")
    }

    func testApplicationOpenURLCapsExactly5000IsUnchanged() throws {
        let delegate = AppDelegate()
        var receivedText: String?
        TranslationPanelNotifier.shared.triggerSubject.sink { req in
            receivedText = req.text
        }.store(in: &cancellables)

        let exactText = String(repeating: "b", count: 5000)
        let encoded = exactText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? exactText
        let url = try XCTUnwrap(URL(string: "translatz://?text=\(encoded)"))
        delegate.application(NSApp, open: [url])

        let result = try XCTUnwrap(receivedText)
        XCTAssertEqual(result.count, 5000)
    }
}
