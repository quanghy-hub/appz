@testable import AppzTranslation
import Foundation
import XCTest

// MARK: - OfflinePhrasebook exact-match tests

final class OfflinePhrasebookTests: XCTestCase {
    // MARK: Direct matches

    func testKnownPhraseEnToVi() {
        XCTAssertEqual(OfflinePhrasebook.translate("hello world"), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("Hello World"), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("  thank you  "), "cảm ơn")
        XCTAssertEqual(OfflinePhrasebook.translate("yes"), "vâng")
        XCTAssertEqual(OfflinePhrasebook.translate("no"), "không")
        XCTAssertEqual(OfflinePhrasebook.translate("hello"), "xin chào")
        XCTAssertEqual(OfflinePhrasebook.translate("goodbye"), "tạm biệt")
        XCTAssertEqual(OfflinePhrasebook.translate("i love you"), "tôi yêu bạn")
    }

    func testTrailingPunctuationStripping() {
        XCTAssertEqual(OfflinePhrasebook.translate("hello!"), "xin chào")
        XCTAssertEqual(OfflinePhrasebook.translate("Hello World..."), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("Thank you?!"), "cảm ơn")
        // "?" at end of known phrase "what is your name?" — normalize strips trailing "?" then lookup key contains "?"
        // The stored key is "what is your name?" so after strip of trailing "?" we get "what is your name"
        // but normalize only strips trailing *punctuation* characters one at a time.
        // Key in dict is "what is your name?" — normalized key = "what is your name?"
        // Input "What is your name?" → normalized → "what is your name?" ✓
        XCTAssertEqual(OfflinePhrasebook.translate("What is your name?"), "bạn tên là gì?")
    }

    // MARK: Bidirectional

    func testBidirectionalTranslation() {
        XCTAssertEqual(OfflinePhrasebook.translate("hello", from: .english, to: .vietnamese), "xin chào")
        XCTAssertEqual(OfflinePhrasebook.translate("xin chào", from: .vietnamese, to: .english), "hello")
        XCTAssertEqual(OfflinePhrasebook.translate("xin chào thế giới!", from: .vietnamese, to: .english), "hello world")
    }

    // MARK: Unsupported pairs → nil

    func testUnsupportedPairReturnsNil() {
        XCTAssertNil(OfflinePhrasebook.translate("hello", from: .english, to: .chinese))
        XCTAssertNil(OfflinePhrasebook.translate("hello", from: .chinese, to: .english))
    }

    // MARK: Exact-only: no word-by-word fallback (regression for mixed-language bug)

    func testNoWordByWordFallback() {
        XCTAssertNil(OfflinePhrasebook.translate("i love this software"))
        XCTAssertNil(OfflinePhrasebook.translate("hello friend"))
        XCTAssertNil(OfflinePhrasebook.translate("completely unknown phrase xyz"))
        XCTAssertNil(OfflinePhrasebook.translate(""))
        XCTAssertNil(OfflinePhrasebook.translate("   "))
    }

    // MARK: isPairSupported

    func testIsPairSupported() {
        XCTAssertTrue(OfflinePhrasebook.isPairSupported(source: .english, target: .vietnamese))
        XCTAssertTrue(OfflinePhrasebook.isPairSupported(source: .vietnamese, target: .english))
        XCTAssertFalse(OfflinePhrasebook.isPairSupported(source: .english, target: .chinese))
        XCTAssertFalse(OfflinePhrasebook.isPairSupported(source: .chinese, target: .vietnamese))
    }
}

// MARK: - OfflineTranslator tests

@MainActor
final class OfflineTranslatorTests: XCTestCase {
    func testExactMatchReturnsResult() async throws {
        let translator = OfflineTranslator()
        XCTAssertEqual(translator.name, "Offline phrasebook")

        let result = try await translator.translate(text: "Hello world!", from: .english, to: .vietnamese)
        XCTAssertEqual(result.text, "xin chào thế giới")
        XCTAssertEqual(result.engineName, "Offline phrasebook")
        XCTAssertEqual(result.sourceLanguage, .english)
        XCTAssertEqual(result.targetLanguage, .vietnamese)
        XCTAssertEqual(result.sourceText, "Hello world!")
    }

    func testUnknownPhraseThrowsNotAvailable() async {
        let translator = OfflineTranslator()
        do {
            _ = try await translator.translate(text: "Random unknown sentence", from: .english, to: .vietnamese)
            XCTFail("Expected OfflineTranslationError.notAvailable")
        } catch let error as OfflineTranslationError {
            XCTAssertEqual(error, .notAvailable)
            XCTAssertNotNil(error.errorDescription)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testUnsupportedPairThrowsPairNotSupported() async {
        let translator = OfflineTranslator()
        do {
            _ = try await translator.translate(text: "hello", from: .english, to: .chinese)
            XCTFail("Expected OfflineTranslationError.pairNotSupported")
        } catch let error as OfflineTranslationError {
            XCTAssertEqual(error, .pairNotSupported)
            XCTAssertNotNil(error.errorDescription)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testEmptyTextReturnsEmptyResult() async throws {
        let translator = OfflineTranslator()
        let result = try await translator.translate(text: "   ", from: .english, to: .vietnamese)
        XCTAssertEqual(result.text, "")
    }

    func testTryTranslateResultHit() {
        let translator = OfflineTranslator()
        let hit = translator.tryTranslateResult(text: "Thank you!", from: .english, to: .vietnamese)
        XCTAssertNotNil(hit)
        XCTAssertEqual(hit?.text, "cảm ơn")
        XCTAssertEqual(hit?.engineName, "Offline phrasebook")
    }

    func testTryTranslateResultMiss() {
        let translator = OfflineTranslator()
        let miss = translator.tryTranslateResult(text: "Unknown text here", from: .english, to: .vietnamese)
        XCTAssertNil(miss)
    }

    func testTryTranslateResultUnsupportedPair() {
        let translator = OfflineTranslator()
        let miss = translator.tryTranslateResult(text: "hello", from: .english, to: .chinese)
        XCTAssertNil(miss)
    }

    func testTryTranslateResultEmptyText() {
        let translator = OfflineTranslator()
        let miss = translator.tryTranslateResult(text: "", from: .english, to: .vietnamese)
        XCTAssertNil(miss)
    }
}
