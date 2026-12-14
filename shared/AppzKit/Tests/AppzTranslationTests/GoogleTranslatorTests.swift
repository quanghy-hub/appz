import AppzTranslation
import Foundation
import XCTest

final class GoogleTranslatorTests: XCTestCase {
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
            let responseJson = "[[[\"Xin chào\",\"Hello\",null,null,1]],null,\"en\",null,null,null,null,[]]"
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(responseJson.utf8))
        }

        let translator = GoogleTranslator(session: session)
        let result = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)

        XCTAssertEqual(result.text, "Xin chào")
        XCTAssertEqual(result.sourceText, "Hello")
        XCTAssertEqual(result.sourceLanguage, .english)
        XCTAssertEqual(result.targetLanguage, .vietnamese)
        XCTAssertEqual(result.engineName, "Google Translate")
        XCTAssertNil(result.fallbackNotice)

        XCTAssertNotNil(capturedRequest)
        XCTAssertEqual(capturedRequest?.timeoutInterval, 15)
        XCTAssertEqual(capturedRequest?.httpMethod, "GET")
        XCTAssertEqual(capturedRequest?.value(forHTTPHeaderField: "User-Agent"), "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36")

        let components = try URLComponents(url: XCTUnwrap(capturedRequest?.url), resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.scheme, "https")
        XCTAssertEqual(components?.host, "translate.googleapis.com")
        XCTAssertEqual(components?.path, "/translate_a/single")
        let queryItems = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(queryItems["client"], "gtx")
        XCTAssertEqual(queryItems["sl"], "en")
        XCTAssertEqual(queryItems["tl"], "vi")
        XCTAssertEqual(queryItems["dt"], "t")
        XCTAssertEqual(queryItems["q"], "Hello")
    }

    @MainActor
    func testTranslatesMultiSegmentResponseSuccessfully() async throws {
        URLProtocolStub.setHandler { request in
            let responseJson = "[[[\"Xin chào \",\"Hello \"],[\"thế giới!\",\"world!\"]],null,\"en\"]"
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(responseJson.utf8))
        }

        let translator = GoogleTranslator(session: session)
        let result = try await translator.translate(text: "Hello world!", from: .english, to: .vietnamese)

        XCTAssertEqual(result.text, "Xin chào thế giới!")
    }

    @MainActor
    func testEmptyTextReturnsEmptyWithoutNetworkCall() async throws {
        var networkCalled = false
        URLProtocolStub.setHandler { request in
            networkCalled = true
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        let translator = GoogleTranslator(session: session)
        let result = try await translator.translate(text: "   \n\t ", from: .english, to: .vietnamese)

        XCTAssertFalse(networkCalled)
        XCTAssertEqual(result.text, "")
        XCTAssertEqual(result.engineName, "Google Translate")
    }

    @MainActor
    func testHTTP4xxThrowsError() async {
        URLProtocolStub.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
            return (response, Data("Forbidden".utf8))
        }

        let translator = GoogleTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected HTTP 403 error to be thrown")
        } catch let error as TranslationEngineError {
            // Google is keyless: 403 is a quota/rate-limit problem, not authentication.
            XCTAssertEqual(error.kind, .rateLimited)
            XCTAssertEqual(error.details.domain, "GoogleTranslator")
            XCTAssertEqual(error.details.code, 403)
            XCTAssertEqual(error.details.httpStatus, 403)
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testHTTP5xxThrowsError() async {
        URLProtocolStub.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 502, httpVersion: nil, headerFields: nil)!
            return (response, Data("Bad Gateway".utf8))
        }

        let translator = GoogleTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected HTTP 502 error to be thrown")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network, "5xx is a transient engine problem")
            XCTAssertEqual(error.details.domain, "GoogleTranslator")
            XCTAssertEqual(error.details.code, 502)
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testMalformedJSONThrowsError() async {
        URLProtocolStub.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data("not valid json".utf8))
        }

        let translator = GoogleTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected error on malformed JSON")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .invalidResponse)
            XCTAssertEqual(error.details.domain, "GoogleTranslator")
            XCTAssertEqual(error.details.code, 500)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testEmptyBodyThrowsError() async {
        URLProtocolStub.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        let translator = GoogleTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected error on empty body")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .invalidResponse)
            XCTAssertEqual(error.details.domain, "GoogleTranslator")
            XCTAssertEqual(error.details.code, 500)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testNetworkErrorPropagates() async {
        URLProtocolStub.setHandler { _ in
            throw URLError(.notConnectedToInternet)
        }

        let translator = GoogleTranslator(session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected network error")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network)
            XCTAssertEqual(error.details.urlErrorCode, .notConnectedToInternet)
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }
}
