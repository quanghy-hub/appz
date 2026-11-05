import SwiftUI
@testable import TranslatZ
import XCTest

@MainActor
final class ClipboardPanelMacroFreeStateTests: XCTestCase {
    func testMacroFreeStateIsTypealiasForState() {
        let state: MacroFreeState<Int> = State(wrappedValue: 42)
        XCTAssertEqual(state.wrappedValue, 42)
    }
}
