import Foundation
@testable import TranslatZ
import XCTest

final class OfflinePhrasebookExactMatchTests: XCTestCase {
    func testPhrasebookRejectsPartialAndWordByWordMatches() {
        // Bug regression: word-by-word fallback emitted mixed-language phrases like "i yêu this software"
        XCTAssertNil(OfflinePhrasebook.translate("i love this software"))
        XCTAssertNil(OfflinePhrasebook.translate("hello friend"))
    }
}
