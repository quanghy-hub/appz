import AppKit
import SwiftUI
import Testing
import Vision

/// The result list must redraw when the matches change but their count does not
/// (empty query shows 1 running app, typing shows 1 match): rows keyed by index
/// kept the old row on screen.
@MainActor
struct SearchViewRenderTests {
    private func textView(in view: NSView) -> SearchTextView? {
        if let found = view as? SearchTextView {
            return found
        }
        for sub in view.subviews {
            if let found = textView(in: sub) {
                return found
            }
        }
        return nil
    }

    private func renderedText(of view: NSView) throws -> [String] {
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = try #require(rep.cgImage)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    /// Polls the rendered text until `predicate` holds. Vision OCR of a live view is not
    /// instant, so a fixed sleep is either too short (flaky) or needlessly slow.
    private func waitForRenderedText(
        of view: NSView,
        timeout: TimeInterval = 5,
        until predicate: ([String]) -> Bool
    ) throws -> [String] {
        let deadline = Date().addingTimeInterval(timeout)
        var last: [String] = []
        while Date() < deadline {
            view.displayIfNeeded()
            last = try renderedText(of: view)
            if predicate(last) {
                return last
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05)) // sub-allow fixed sleep: pump the run loop between UI render polls
        }
        return last
    }

    @Test func typedQueryReplacesRowWhenCountStaysTheSame() async throws {
        let suite = "seek.tests.render.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let xcode = AppEntry(
            name: "Xcode", fileName: "Xcode",
            url: URL(fileURLWithPath: "/Applications/Xcode.app"), bundleID: "com.apple.dt.Xcode"
        )
        let finder = AppEntry(
            name: "Finder", fileName: "Finder",
            url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), bundleID: "com.apple.finder"
        )
        let viewModel = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [finder] },
            scanner: { [xcode, finder] },
            launcher: { _, _ in },
            folderScanner: { _ in FolderScanResult(entries: [], truncated: false, unreadableRoots: []) },
            folderRootsProvider: { [] },
            recentApps: RecentStore(defaults: defaults, key: "recentApps"),
            recentFolders: RecentStore(defaults: defaults, key: "recentFolders")
        )
        let panel = SearchPanel()
        defer { panel.orderOut(nil) }
        panel.contentView = NSHostingView(rootView: SearchView(viewModel: viewModel))
        panel.setFrame(
            NSRect(x: 100, y: 300, width: 680, height: PanelGeometry.clampedPanelHeight(resultCount: 1)),
            display: true
        )
        viewModel.refreshIndex(force: true)
        panel.makeKeyAndOrderFront(nil)

        let browsing = await TestHelpers.eventually(timeout: 3.0) {
            await MainActor.run { viewModel.results.map(\.name) == ["Finder"] }
        }
        #expect(browsing)

        let content = try #require(panel.contentView)
        let field = try #require(textView(in: content))
        let focused = TestHelpers.waitUntil(timeout: 3.0) { field.window?.firstResponder === field }
        #expect(focused, "the search text view should own the keyboard focus")

        field.insertText("xcode", replacementRange: NSRange(location: NSNotFound, length: 0))
        let typed = await TestHelpers.eventually(timeout: 3.0) {
            await MainActor.run { viewModel.results.map(\.name) == ["Xcode"] }
        }
        #expect(typed)

        let shown = try waitForRenderedText(of: content) { $0.contains("Xcode") }
        #expect(shown.contains("Xcode"), "rendered: \(shown)")
        #expect(!shown.contains("Finder"), "rendered: \(shown)")
    }
}
