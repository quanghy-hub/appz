@testable import AppzTranslation
import Foundation
import XCTest

final class OfflinePhrasebookExactMatchTests: XCTestCase {
    func testPhrasebookRejectsPartialAndWordByWordMatches() {
        // Bug regression: word-by-word fallback emitted mixed-language phrases like "i yêu this software"
        XCTAssertNil(OfflinePhrasebook.translate("i love this software"))
        XCTAssertNil(OfflinePhrasebook.translate("hello friend"))
    }

    // MARK: - Positive en→vi table

    func testEnToViKnownPairs() {
        // Five exact-match pairs drawn directly from OfflinePhrasebook.enToVi
        let cases: [(input: String, expected: String)] = [
            ("hello", "xin chào"),
            ("good morning", "chào buổi sáng"),
            ("thank you", "cảm ơn"),
            ("goodbye", "tạm biệt"),
            ("i love you", "tôi yêu bạn")
        ]
        for (input, expected) in cases {
            XCTAssertEqual(
                OfflinePhrasebook.translate(input, from: .english, to: .vietnamese),
                expected,
                "Expected translation for '\(input)'"
            )
        }
    }

    // MARK: - Positive vi→en direction (two of the above pairs reversed)

    func testViToEnKnownPairs() {
        XCTAssertEqual(
            OfflinePhrasebook.translate("xin chào", from: .vietnamese, to: .english),
            "hello"
        )
        XCTAssertEqual(
            OfflinePhrasebook.translate("tạm biệt", from: .vietnamese, to: .english),
            "goodbye"
        )
    }

    // MARK: - Normalisation edge cases

    func testCaseInsensitiveMatch() {
        // Uppercase input should resolve to the same translation as lowercase
        XCTAssertEqual(
            OfflinePhrasebook.translate("HELLO", from: .english, to: .vietnamese),
            "xin chào"
        )
    }

    func testTrailingPunctuationIsStripped() {
        // normalize() removes trailing punctuation before lookup
        XCTAssertEqual(
            OfflinePhrasebook.translate("hello!", from: .english, to: .vietnamese),
            "xin chào"
        )
    }

    func testSurroundingWhitespaceIsIgnored() {
        XCTAssertEqual(
            OfflinePhrasebook.translate("  hello  ", from: .english, to: .vietnamese),
            "xin chào"
        )
    }
}
