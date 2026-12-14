import AppKit
import AppzClipboard
import Foundation
import SwiftUI

/// Shared fixture for the ClipboardPanel AppKit test suites: isolated
/// defaults suite, temp storage, pasteboard, store, settings, panel and
/// panel state, plus the view factory the suites all duplicated.
@MainActor
final class ClipboardPanelHarness {
    var tempDirectory: URL!
    var suiteName: String!
    var defaults: UserDefaults!
    var store: ClipboardHistoryStore!
    var clipboardManager: ClipboardManager!
    var appSettings: AppSettings!
    var panel: ClipboardPanel!
    var panelState = ClipboardPanelState()
    var dummyImage: NSImage!
    var testPasteboard: NSPasteboard!
    let pasteTargetProcessIdentifier: pid_t?

    init(label: String, pasteTargetProcessIdentifier: pid_t?) {
        self.pasteTargetProcessIdentifier = pasteTargetProcessIdentifier

        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("textz-\(label)-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)

        suiteName = "test.clipboard.\(label).\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!

        store = ClipboardHistoryStore(limit: 10, storageDirectory: tempDirectory)
        testPasteboard = NSPasteboard(name: NSPasteboard.Name("test.\(label).\(UUID().uuidString)"))
        clipboardManager = ClipboardManager(pasteboard: testPasteboard)
        appSettings = AppSettings(defaults: defaults)

        panel = ClipboardPanel(
            contentRect: NSRect(x: 100, y: 100, width: 400, height: 400),
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: pasteTargetProcessIdentifier
        )

        dummyImage = TestHelpers.makePNGImage()
    }

    func makeView() -> ClipboardPanelView {
        ClipboardPanelView(
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: pasteTargetProcessIdentifier,
            panel: panel,
            state: panelState
        )
    }

    func tearDown() {
        panel?.orderOut(nil)
        panel = nil
        appSettings = nil
        clipboardManager = nil
        testPasteboard = nil
        store = nil
        defaults?.removePersistentDomain(forName: suiteName)
        defaults = nil
        try? FileManager.default.removeItem(at: tempDirectory)
        ClipboardPanel.onRequestTranslation = nil
    }
}
