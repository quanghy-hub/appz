import AppzTranslation
import Foundation
import XCTest

final class YoudaoTranslatorTests: XCTestCase {
    fileprivate var session: URLSession!

    override func setUp() {
        super.setUp()
        session = URLProtocolStub.makeSession()
    }

    override func tearDown() {
        URLProtocolStub.reset()
        session = nil
        super.tearDown()
    }

    // MARK: - Claim 3(a): UTF-16 Sign Calculation with Emoji / Non-BMP string

    func testSignCalculationWithEmojiAgainstPrecomputedExpectedSign() {
        let text = "😀12345678901234567890"
        let appId = "testAppId"
        let appKey = "testAppKey"
        let salt = "testSalt"
        let curtime = "1700000000"

        // Precomputed expected sign using Youdao Java String.length / UTF-16 slice semantics:
        // UTF-16 length of "😀12345678901234567890" is 22.
        // First 10 UTF-16 units: "😀12345678"
        // Last 10 UTF-16 units: "1234567890"
        // qInput = "😀12345678" + "22" + "1234567890" = "😀12345678221234567890"
        // signStr = "testAppId😀12345678221234567890testSalt1700000000testAppKey"
        // SHA-256 = d84c41f4237c80bd0e7a67d640d18360ae4505fa2962468c9df8bbbc831403c1
        let expectedSign = "d84c41f4237c80bd0e7a67d640d18360ae4505fa2962468c9df8bbbc831403c1"

        let calculatedSign = YoudaoTranslator.calculateSign(
            appId: appId,
            text: text,
            salt: salt,
            curtime: curtime,
            appKey: appKey
        )

        XCTAssertEqual(calculatedSign, expectedSign)
    }

    // MARK: - Claim 3(b): Fallback to Google does NOT append notice to result.text

    @MainActor
    func testFreeModeFallbackToGoogleSetsFallbackNoticeAndKeepsTextClean() async throws {
        var googleCalled = false
        URLProtocolStub.setHandler { request in
            googleCalled = true
            let responseJson = "[[[\"Xin chào\",\"Hello\",null,null,1]],null,\"en\",null,null,null,null,[]]"
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(responseJson.utf8))
        }

        let translator = YoudaoTranslator(session: session)
        let result = try await translator.translate(text: "Hello", from: .english, to: .vietnamese)

        XCTAssertTrue(googleCalled)
        XCTAssertEqual(result.text, "Xin chào", "Notice must NOT be appended to result.text")
        XCTAssertNotNil(result.fallbackNotice, "Notice must be stored in fallbackNotice")
        XCTAssertFalse(result.fallbackNotice?.contains("\n") ?? true, "fallbackNotice should not have newline prefix")
        XCTAssertTrue(result.fallbackNotice?.contains("Free Youdao does not support English-Vietnamese") ?? false)
        XCTAssertEqual(result.engineName, "Youdao Translate (Google Fallback)")
    }

    // MARK: - Claim 1 & 2: Official Mode Request Details and Timeout

    @MainActor
    func testOfficialModeTranslatesSuccessfullyAndVerifiesRequest() async throws {
        var capturedRequest: URLRequest?
        URLProtocolStub.setHandler { request in
            capturedRequest = request
            let json = """
            {
                "errorCode": "0",
                "translation": ["你好"]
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

        let translator = YoudaoTranslator(appId: "myAppId", appKey: "myAppKey", session: session)
        let result = try await translator.translate(text: "Hello", from: .english, to: .chinese)

        XCTAssertEqual(result.text, "你好")
        XCTAssertEqual(result.engineName, "Youdao Translate (Official)")
        XCTAssertNil(result.fallbackNotice)

        XCTAssertNotNil(capturedRequest)
        XCTAssertEqual(capturedRequest?.timeoutInterval, 15)
        XCTAssertEqual(capturedRequest?.httpMethod, "POST")
        XCTAssertEqual(capturedRequest?.url?.absoluteString, "https://openapi.youdao.com/api")
        XCTAssertEqual(capturedRequest?.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")

        let bodyData = try XCTUnwrap(capturedRequest?.httpBody)
        let bodyString = try XCTUnwrap(String(data: bodyData, encoding: .utf8))
        let bodyComponents = URLComponents(string: "?" + bodyString)
        let items = Dictionary(uniqueKeysWithValues: (bodyComponents?.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        XCTAssertEqual(items["q"], "Hello")
        XCTAssertEqual(items["from"], "en")
        XCTAssertEqual(items["to"], "zh-CHS")
        XCTAssertEqual(items["appKey"], "myAppId")
        XCTAssertEqual(items["signType"], "v3")
        XCTAssertNotNil(items["salt"])
        XCTAssertNotNil(items["curtime"])
        XCTAssertNotNil(items["sign"])
    }

    @MainActor
    func testOfficialModeErrorCodeThrowsError() async {
        URLProtocolStub.setHandler { request in
            let json = "{\"errorCode\": \"108\"}"
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let translator = YoudaoTranslator(appId: "myAppId", appKey: "myAppKey", session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .chinese)
            XCTFail("Expected error for non-zero errorCode")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .authentication, "108 is an invalid App ID")
            XCTAssertEqual(error.details.domain, "YoudaoTranslator")
            XCTAssertEqual(error.details.code, 500)
            XCTAssertTrue(error.localizedDescription.contains("108"))
            XCTAssertFalse(error.isRetryable)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testOfficialModeHTTP500ThrowsError() async {
        URLProtocolStub.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        let translator = YoudaoTranslator(appId: "myAppId", appKey: "myAppKey", session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .chinese)
            XCTFail("Expected HTTP 500 error")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network)
            XCTAssertEqual(error.details.domain, "YoudaoTranslator")
            XCTAssertEqual(error.details.code, 500)
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testOfficialModeNoTranslationFoundThrowsError() async {
        URLProtocolStub.setHandler { request in
            let json = "{\"errorCode\": \"0\", \"translation\": []}"
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let translator = YoudaoTranslator(appId: "myAppId", appKey: "myAppKey", session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .chinese)
            XCTFail("Expected error for empty translation array")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .invalidResponse)
            XCTAssertEqual(error.details.domain, "YoudaoTranslator")
            XCTAssertEqual(error.details.code, 500)
            XCTAssertTrue(error.localizedDescription.contains("No translation found"))
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    @MainActor
    func testOfficialModeWithLongTextUsesUtf16SlicesInRequest() async throws {
        var capturedRequest: URLRequest?
        URLProtocolStub.setHandler { request in
            capturedRequest = request
            let json = "{\"errorCode\": \"0\", \"translation\": [\"你好世界\"]}"
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let longText = "😀12345678901234567890"
        let translator = YoudaoTranslator(appId: "myAppId", appKey: "myAppKey", session: session)
        let result = try await translator.translate(text: longText, from: .english, to: .chinese)

        XCTAssertEqual(result.text, "你好世界")
        let bodyData = try XCTUnwrap(capturedRequest?.httpBody)
        let bodyString = try XCTUnwrap(String(data: bodyData, encoding: .utf8))
        let bodyComponents = URLComponents(string: "?" + bodyString)
        let items = Dictionary(uniqueKeysWithValues: (bodyComponents?.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        let salt = try XCTUnwrap(items["salt"])
        let curtime = try XCTUnwrap(items["curtime"])
        let sign = try XCTUnwrap(items["sign"])

        let expectedSign = YoudaoTranslator.calculateSign(
            appId: "myAppId",
            text: longText,
            salt: salt,
            curtime: curtime,
            appKey: "myAppKey"
        )
        XCTAssertEqual(sign, expectedSign)
    }
}

// MARK: - Suggest Mode (Free Mode English-Chinese)

@MainActor
extension YoudaoTranslatorTests {
    func testFreeModeSuggestTranslatesSuccessfullyAndVerifiesRequest() async throws {
        var capturedRequest: URLRequest?
        URLProtocolStub.setHandler { request in
            capturedRequest = request
            let json = """
            {
                "data": {
                    "entries": [
                        { "explain": "n. 你好；问候" }
                    ]
                }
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

        let translator = YoudaoTranslator(session: session)
        let result = try await translator.translate(text: "hello", from: .english, to: .chinese)

        XCTAssertEqual(result.text, "n. 你好；问候")
        XCTAssertEqual(result.engineName, "Youdao Translate (Suggest)")

        XCTAssertNotNil(capturedRequest)
        XCTAssertEqual(capturedRequest?.timeoutInterval, 15)
        XCTAssertEqual(capturedRequest?.httpMethod, "GET")
        XCTAssertEqual(capturedRequest?.value(forHTTPHeaderField: "User-Agent"), "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36")

        let components = try URLComponents(url: XCTUnwrap(capturedRequest?.url), resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.host, "dict.youdao.com")
        XCTAssertEqual(components?.path, "/suggest")
        let queryItems = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(queryItems["q"], "hello")
        XCTAssertEqual(queryItems["num"], "1")
        XCTAssertEqual(queryItems["doctype"], "json")
    }

    func testFreeModeChineseToEnglishSuggestTranslatesSuccessfully() async throws {
        URLProtocolStub.setHandler { request in
            let json = "{\"data\": {\"entries\": [{\"explain\": \"hello; hi\"}]}}"
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let translator = YoudaoTranslator(session: session)
        let result = try await translator.translate(text: "你好", from: .chinese, to: .english)
        XCTAssertEqual(result.text, "hello; hi")
    }

    func testFreeModeSuggestNoEntriesThrows404() async {
        URLProtocolStub.setHandler { request in
            let json = "{\"data\": {\"entries\": []}}"
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let translator = YoudaoTranslator(session: session)
        do {
            _ = try await translator.translate(text: "unknownxyz", from: .english, to: .chinese)
            XCTFail("Expected 404 for empty entries")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .invalidResponse)
            XCTAssertEqual(error.details.domain, "YoudaoTranslator")
            XCTAssertEqual(error.details.code, 404)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testFreeModeSuggestMalformedJSONThrowsError() async {
        URLProtocolStub.setHandler { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data("invalid".utf8))
        }

        let translator = YoudaoTranslator(session: session)
        do {
            _ = try await translator.translate(text: "hello", from: .english, to: .chinese)
            XCTFail("Expected error on invalid JSON")
        } catch {
            // Success
        }
    }

    func testFreeModeSuggestNetworkErrorPropagates() async {
        URLProtocolStub.setHandler { _ in
            throw URLError(.notConnectedToInternet)
        }

        let translator = YoudaoTranslator(session: session)
        do {
            _ = try await translator.translate(text: "hello", from: .english, to: .chinese)
            XCTFail("Expected network error")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network)
            XCTAssertEqual(error.details.urlErrorCode, .notConnectedToInternet)
            XCTAssertEqual(error.details.domain, "YoudaoTranslator")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testEmptyTextReturnsEmptyWithoutNetworkCall() async throws {
        var networkCalled = false
        URLProtocolStub.setHandler { request in
            networkCalled = true
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        let translator = YoudaoTranslator(session: session)
        let result = try await translator.translate(text: "   ", from: .english, to: .chinese)

        XCTAssertFalse(networkCalled)
        XCTAssertEqual(result.text, "")
    }

    func testUpdateCredentialsSwitchesToOfficialMode() async throws {
        var officialCalled = false
        URLProtocolStub.setHandler { request in
            if request.url?.absoluteString == "https://openapi.youdao.com/api" {
                officialCalled = true
                let json = "{\"errorCode\": \"0\", \"translation\": [\"世界\"]}"
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!, Data())
        }

        let translator = YoudaoTranslator(session: session)
        translator.updateCredentials(appId: "newAppId", appKey: "newAppKey")
        let result = try await translator.translate(text: "world", from: .english, to: .chinese)

        XCTAssertTrue(officialCalled)
        XCTAssertEqual(result.text, "世界")
    }
}
