import AppKit
@testable import TranslatZ
import XCTest

final class PanelActionsWiringTests: XCTestCase {
    @MainActor
    func testAppDelegateConformsToPanelActionsAndWiresWindowManager() {
        let delegate = AppDelegate()
        XCTAssertTrue(delegate is PanelActions)
        XCTAssertIdentical(delegate.windowManager.panelActions, delegate)
    }

    @MainActor
    func testPanelWindowManagerPassesPanelActionsToActionPanel() {
        let manager = TranslationManager()
        let settings = AppSettings()
        let windowManager = PanelWindowManager(manager: manager, appSettings: settings)

        final class MockPanelActions: PanelActions {
            let clipboardManager = ClipboardManager()
            var clipboardHistoryStore: ClipboardHistoryStore! = ClipboardHistoryStore(limit: 10)
        }

        let mockActions = MockPanelActions()
        windowManager.panelActions = mockActions

        let selection = CapturedSelection(
            kind: .text("test"),
            sourceProcessIdentifier: 0
        )
        windowManager.showActionPanel(for: selection)

        XCTAssertNotNil(windowManager.actionPanel)
        XCTAssertIdentical(windowManager.actionPanel?.panelActions, mockActions)

        windowManager.actionPanel?.orderOut(nil)
    }
}
