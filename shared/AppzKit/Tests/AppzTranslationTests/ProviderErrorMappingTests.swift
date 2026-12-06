import AppzTranslation
import Foundation
import XCTest

/// URLProtocol-stub coverage of every provider's error mapping:
/// success, auth error, timeout, malformed body and cancellation. No real network.
final class ProviderErrorMappingTests: ProviderErrorMappingTestCase {
    // MARK: - MyMemory

    @MainActor
    func testMyMemoryUnauthorizedMapsToAuthentication() async {
        URLProtocolStub.setHandler(respond(401, body: "unauthorized"))

        do {
            _ = try await MyMemoryTranslator(session: session).translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected an authentication failure")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .authentication)
            XCTAssertEqual(error.details.httpStatus, 401)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testMyMemoryTimeoutMapsToRetryableNetworkFailure() async {
        URLProtocolStub.setHandler(networkFailure(.timedOut))

        do {
            _ = try await MyMemoryTranslator(session: session).translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected a timeout")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network)
            XCTAssertEqual(error.details.urlErrorCode, .timedOut)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testMyMemoryMalformedBodyMapsToInvalidResponse() async {
        URLProtocolStub.setHandler(respond(200, body: "not json"))

        do {
            _ = try await MyMemoryTranslator(session: session).translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected an invalid response")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .invalidResponse)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testMyMemoryCancellationIsTypedAndNotRetryable() async {
        URLProtocolStub.setHandler(networkFailure(.cancelled))

        do {
            _ = try await MyMemoryTranslator(session: session).translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected cancellation")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .cancelled)
            XCTAssertFalse(error.isRetryable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - Youdao

    @MainActor
    func testYoudaoCredentialCodeMapsToAuthentication() async {
        URLProtocolStub.setHandler(respond(200, body: "{\"errorCode\": \"202\"}"))

        let translator = YoudaoTranslator(appId: "appId", appKey: "appKey", session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .chinese)
            XCTFail("Expected an authentication failure for errorCode 202")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .authentication)
            XCTAssertTrue(error.localizedDescription.contains("202"))
            XCTAssertFalse(error.isRetryable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testYoudaoRateLimitCodeMapsToRateLimited() async {
        URLProtocolStub.setHandler(respond(200, body: "{\"errorCode\": \"411\"}"))

        let translator = YoudaoTranslator(appId: "appId", appKey: "appKey", session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .chinese)
            XCTFail("Expected a rate limit failure for errorCode 411")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .rateLimited)
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testYoudaoUnsupportedLanguageCodeMapsToUnsupportedLanguage() async {
        URLProtocolStub.setHandler(respond(200, body: "{\"errorCode\": \"501\"}"))

        let translator = YoudaoTranslator(appId: "appId", appKey: "appKey", session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .chinese)
            XCTFail("Expected unsupported language for errorCode 501")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .unsupportedLanguage)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testYoudaoUnauthorizedHTTPMapsToAuthentication() async {
        URLProtocolStub.setHandler(respond(401, body: "unauthorized"))

        let translator = YoudaoTranslator(appId: "appId", appKey: "appKey", session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .chinese)
            XCTFail("Expected an authentication failure")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .authentication)
            XCTAssertEqual(error.details.httpStatus, 401)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testYoudaoTimeoutMapsToRetryableNetworkFailure() async {
        URLProtocolStub.setHandler(networkFailure(.timedOut))

        let translator = YoudaoTranslator(appId: "appId", appKey: "appKey", session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .chinese)
            XCTFail("Expected a timeout")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network)
            XCTAssertEqual(error.details.urlErrorCode, .timedOut)
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testYoudaoMalformedBodyMapsToInvalidResponse() async {
        URLProtocolStub.setHandler(respond(200, body: "not json"))

        let translator = YoudaoTranslator(appId: "appId", appKey: "appKey", session: session)
        do {
            _ = try await translator.translate(text: "Hello", from: .english, to: .chinese)
            XCTFail("Expected an invalid response")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .invalidResponse)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testYoudaoFreeModeCancellationIsTypedAndNotRetryable() async {
        URLProtocolStub.setHandler(networkFailure(.cancelled))

        let translator = YoudaoTranslator(session: session)
        do {
            _ = try await translator.translate(text: "hello", from: .english, to: .chinese)
            XCTFail("Expected cancellation")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .cancelled)
            XCTAssertFalse(error.isRetryable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - Offline provider

    @MainActor
    func testOfflineProviderSuccessAndUnsupportedPair() async throws {
        let offline = OfflineTranslator()
        let result = try await offline.translate(text: "hello", from: .english, to: .vietnamese)
        XCTAssertEqual(result.text, "xin chào")
        XCTAssertEqual(offline.identifier, .offline)
        XCTAssertTrue(offline.isOffline)
        XCTAssertFalse(offline.supports(from: .chinese, to: .english))
    }

    @MainActor
    func testOfflineProviderUnsupportedPairMapsToUnsupportedLanguageViaManager() {
        let offline = ScriptedTranslationEngine(name: "Offline (en→vi)", identifier: .offline)
        offline.supportsAllPairs = false
        // The manager maps `OfflineTranslationError` onto `unsupportedLanguage`.
        let error = TranslationEngineError.normalized(
            OfflineTranslationError.pairNotSupported,
            engine: offline.name,
            domain: offline.failureDomain
        )
        XCTAssertEqual(error.kind, .unsupportedLanguage)
        XCTAssertEqual(error.engine, "Offline (en→vi)")
    }
}
