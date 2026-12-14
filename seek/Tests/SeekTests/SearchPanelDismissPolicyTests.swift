import Testing

/// The resign-key debounce must be a pure, testable decision.
@MainActor
@Suite("SearchPanel dismiss policy")
struct SearchPanelDismissPolicyTests {
    @Test func visibleButNoLongerKeyDismisses() {
        #expect(SearchPanel.shouldDismissAfterResign(isVisible: true, isKeyWindow: false))
    }

    @Test func regainedKeyWindowKeepsThePanelOpen() {
        // An IME candidate window steals the key for a moment; focus came back.
        #expect(!SearchPanel.shouldDismissAfterResign(isVisible: true, isKeyWindow: true))
    }

    @Test func hiddenPanelIsNotDismissedTwice() {
        #expect(!SearchPanel.shouldDismissAfterResign(isVisible: false, isKeyWindow: false))
    }
}
