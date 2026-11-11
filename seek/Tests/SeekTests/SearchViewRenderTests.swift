import AppKit
@testable import Seek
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
        try await Task.sleep(for: .milliseconds(400))
        #expect(viewModel.results.map(\.name) == ["Finder"])

        let content = try #require(panel.contentView)
        let field = try #require(textView(in: content))
        field.insertText("xcode", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .milliseconds(400))
        #expect(viewModel.results.map(\.name) == ["Xcode"])

        let shown = try renderedText(of: content)
        #expect(shown.contains("Xcode"), "rendered: \(shown)")
        #expect(!shown.contains("Finder"), "rendered: \(shown)")
    }
}
