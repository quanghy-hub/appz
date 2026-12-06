import AppzTranslation
import Foundation
import XCTest

final class MyMemoryTranslatorTests: XCTestCase {
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        session = URLProtocolStub.makeSession()
    }

    override func tearDown() {
        URLProtocolStub.reset()
        session = nil
        super.tearDown()
    }

    @MainActor
    func testTranslatesSuccessfullyAndVerifiesRequest() async throws {
        var capturedRequest: URLRequest?
        URLProtocolStub.setHandler { request in
            capturedRequest = request
            let json = """
            {
                "responseData": { "translatedText": "Xin chào" },
                "responseStatus": 200,
                "matches": []
            }
            """
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(json.utf8))
        }

        let translator = MyMemoryTranslator(session: session)
        let result = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)

        XCTAssertEqual(result.text, "Xin chào")
        XCTAssertEqual(result.sourceText, "Hello")
        XCTAssertEqual(result.sourceLanguage, .english)
        XCTAssertEqual(result.targetLanguage, .vietnamese)
        XCTAssertEqual(result.engineName, "MyMemory Translate")

        XCTAssertNotNil(capturedRequest)
        XCTAssertEqual(capturedRequest?.timeoutInterval, 15)
        XCTAssertEqual(capturedRequest?.httpMethod, "GET")
        XCTAssertEqual(capturedRequest?.value(forHTTPHeaderField: "User-Agent"), "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36")

        let components = try URLComponents(url: XCTUnwrap(capturedRequest?.url), resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.scheme, "https")
        XCTAssertEqual(components?.host, "api.mymemory.translated.net")
        XCTAssertEqual(components?.path, "/get")
        let queryItems = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(queryItems["q"], "Hello")
        XCTAssertEqual(queryItems["langpair"], "en|vi")
    }

    @MainActor
    func testEmptyTextReturnsEmptyWithoutNetworkCall() async throws {
        var networkCalled = false
        URLProtocolStub.setHandler { request in
            networkCalled = true
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        let translator = MyMemoryTranslator(session: session)
        let result = try await translator.translate(text: "", from: .english, to: .vietnamese)

        XCTAssertFalse(networkCalled)
        XCTAssertEqual(result.text, "")
    }

    @MainActor
    func testHTTP4xxThrowsError() async {
        URLProtocolStub.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
            return (response, Data("Not Found".utf8))
        }

        let translator = MyMemoryTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected HTTP 404 error")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .invalidResponse)
            XCTAssertEqual(error.details.domain, "MyMemoryTranslator")
            XCTAssertEqual(error.details.code, 404)
            XCTAssertEqual(error.details.httpStatus, 404)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testHTTP5xxThrowsError() async {
        URLProtocolStub.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
            return (response, Data("Server Error".utf8))
        }

        let translator = MyMemoryTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected HTTP 500 error")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network)
            XCTAssertEqual(error.details.domain, "MyMemoryTranslator")
            XCTAssertEqual(error.details.code, 500)
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testMalformedJSONThrowsError() async {
        URLProtocolStub.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data("{bad_json}".utf8))
        }

        let translator = MyMemoryTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected error on malformed JSON")
        } catch {
            // Success
        }
    }

    @MainActor
    func testEmptyBodyThrowsError() async {
        URLProtocolStub.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        let translator = MyMemoryTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected error on empty body")
        } catch {
            // Success
        }
    }

    @MainActor
    func testNetworkErrorPropagates() async {
        URLProtocolStub.setHandler { _ in
            throw URLError(.timedOut)
        }

        let translator = MyMemoryTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected network timeout error")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network)
            XCTAssertEqual(error.details.urlErrorCode, .timedOut)
            XCTAssertEqual(error.details.domain, "MyMemoryTranslator")
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testResponseStatusNot200ThrowsError() async {
        URLProtocolStub.setHandler { request in
            let json = """
            {
                "responseData": { "translatedText": "" },
                "responseStatus": 403,
                "responseDetails": "Quota exceeded"
            }
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let translator = MyMemoryTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected error for responseStatus 403")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .rateLimited)
            XCTAssertEqual(error.details.domain, "MyMemoryTranslator")
            XCTAssertEqual(error.details.code, 403)
            XCTAssertEqual(error.localizedDescription, "Quota exceeded")
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testBestMatchUsedWhenPrimaryMatchesSource() async throws {
        URLProtocolStub.setHandler { request in
            let json = """
            {
                "responseData": { "translatedText": "hello" },
                "responseStatus": 200,
                "matches": [
                    { "translation": "hello", "match": 0.99 },
                    { "translation": "xin chào", "match": 0.85 },
                    { "translation": "chào", "match": "0.95" }
                ]
            }
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let translator = MyMemoryTranslator(session: session)
        let result = try await translator.translate(text: "hello", from: .english, to: .vietnamese)
        XCTAssertEqual(result.text, "chào")
    }

    // Claim 4: Reject response with status 200 whose translatedText is a known provider error string
    // Case-insensitive prefix match:
    // 1. "QUERY LENGTH LIMIT EXCEEDED"
    // 2. "MYMEMORY WARNING"
    // 3. "PLEASE SELECT TWO DISTINCT LANGUAGES"
    // 4. "INVALID LANGUAGE PAIR"

    @MainActor
    func testRejectsQueryLengthLimitExceeded() async {
        await assertRejectsKnownError(errorText: "QUERY LENGTH LIMIT EXCEEDED: MAXIMUM ALLOWED IS 500 CHARACTERS")
    }

    @MainActor
    func testRejectsMyMemoryWarning() async {
        await assertRejectsKnownError(errorText: "MYMEMORY WARNING: YOU USED ALL AVAILABLE FREE TRANSLATIONS FOR TODAY.")
    }

    @MainActor
    func testRejectsPleaseSelectTwoDistinctLanguages() async {
        await assertRejectsKnownError(errorText: "PLEASE SELECT TWO DISTINCT LANGUAGES")
    }

    @MainActor
    func testRejectsInvalidLanguagePair() async {
        await assertRejectsKnownError(errorText: "INVALID LANGUAGE PAIR SPECIFIED")
    }

    @MainActor
    func testRejectsCaseInsensitiveError() async {
        await assertRejectsKnownError(errorText: "query length limit exceeded")
    }

    @MainActor
    private func assertRejectsKnownError(errorText: String) async {
        URLProtocolStub.setHandler { request in
            let json = """
            {
                "responseData": { "translatedText": "\(errorText)" },
                "responseStatus": 200
            }
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let translator = MyMemoryTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected error to be thrown for error string: \(errorText)")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.details.domain, "MyMemoryTranslator")
            XCTAssertTrue(
                error.localizedDescription.caseInsensitiveCompare(errorText) == .orderedSame
                    || error.localizedDescription == errorText,
                "Provider message must be preserved verbatim, got: \(error.localizedDescription)"
            )
            let expectedKind: TranslationErrorKind = errorText.lowercased().hasPrefix("invalid language pair")
                || errorText.lowercased().hasPrefix("please select two distinct languages")
                ? .unsupportedLanguage
                : .rateLimited
            XCTAssertEqual(error.kind, expectedKind)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }
}
