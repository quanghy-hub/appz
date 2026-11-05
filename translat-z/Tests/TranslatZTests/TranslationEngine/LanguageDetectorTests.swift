import Foundation
import NaturalLanguage
@testable import TranslatZ
import XCTest

final class LanguageDetectorTests: XCTestCase {
    private let detector = LanguageDetector()

    func testTableDrivenLanguageDetection() {
        struct TestCase {
            let input: String
            let expectedCode: String?
            let expectedLanguage: Language?
        }

        let cases: [TestCase] = [
            // Vietnamese
            TestCase(input: "Xin chào, tôi là một lập trình viên.", expectedCode: "vi", expectedLanguage: .vietnamese),
            TestCase(input: "Chào buổi sáng", expectedCode: "vi", expectedLanguage: .vietnamese),
            // English
            TestCase(input: "Hello world, this is a simple English sentence.", expectedCode: "en", expectedLanguage: .english),
            TestCase(input: "Good morning everyone", expectedCode: "en", expectedLanguage: .english),
            // Chinese
            TestCase(input: "你好，这是一个中文句子。", expectedCode: "zh", expectedLanguage: .chinese),
            TestCase(input: "世界你好", expectedCode: "zh", expectedLanguage: .chinese),
            // Japanese (not in Language enum)
            TestCase(input: "こんにちは、元気ですか？", expectedCode: "ja", expectedLanguage: nil),
            TestCase(input: "これはテストです", expectedCode: "ja", expectedLanguage: nil),
            // Korean (not in Language enum)
            TestCase(input: "안녕하세요, 반갑습니다.", expectedCode: "ko", expectedLanguage: nil),
            TestCase(input: "한국어 테스트입니다", expectedCode: "ko", expectedLanguage: nil),
            // French (not in Language enum)
            TestCase(input: "Bonjour tout le monde, comment allez-vous?", expectedCode: "fr", expectedLanguage: nil),
            // Russian (not in Language enum)
            TestCase(input: "Привет мир, это тестовое предложение на русском языке.", expectedCode: "ru", expectedLanguage: nil),
            TestCase(input: "Доброе утро", expectedCode: "ru", expectedLanguage: nil),
            // Thai (not in Language enum)
            TestCase(input: "สวัสดีครับ ยินดีที่ได้รู้จัก", expectedCode: "th", expectedLanguage: nil),
            // Arabic (not in Language enum)
            TestCase(input: "مرحبا بك في هذا الاختبار", expectedCode: "ar", expectedLanguage: nil),
            // Empty / Whitespace / Emoji-only
            TestCase(input: "", expectedCode: nil, expectedLanguage: nil),
            TestCase(input: "   \n\t  ", expectedCode: nil, expectedLanguage: nil),
            TestCase(input: "😀🎉🚀👍🔥", expectedCode: nil, expectedLanguage: nil),
            TestCase(input: "12345 !@#$%^&*()", expectedCode: nil, expectedLanguage: nil)
        ]

        for tc in cases {
            let detectedCode = detector.detectLanguageCode(of: tc.input)
            let detectedLang = detector.detectLanguage(of: tc.input)
            XCTAssertEqual(
                detectedCode,
                tc.expectedCode,
                "Failed code detection for input: '\(tc.input)'"
            )
            XCTAssertEqual(
                detectedLang,
                tc.expectedLanguage,
                "Failed language enum mapping for input: '\(tc.input)'"
            )
        }
    }

    func testMixedTextDetection() {
        // Vietnamese diacritics with some English words
        XCTAssertEqual(
            detector.detectLanguage(of: "Xin chào bạn and welcome to the team"),
            .vietnamese
        )

        // Predominantly Chinese with an English word
        XCTAssertEqual(
            detector.detectLanguage(of: "你好世界 Hello"),
            .chinese
        )

        // Predominantly English with one Han character
        XCTAssertEqual(
            detector.detectLanguage(of: "This is primarily an English sentence with a single character 字 embedded"),
            .english
        )
    }
}
