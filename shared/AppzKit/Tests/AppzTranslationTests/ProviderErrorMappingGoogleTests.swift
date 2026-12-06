import AppzTranslation
import Foundation
import XCTest

/// URLProtocol-stub coverage of every provider's error mapping:
/// success, auth error, timeout, malformed body and cancellation. No real network.
final class ProviderErrorMappingGoogleTests: ProviderErrorMappingTestCase {
    // MARK: - Google

    @MainActor
    func testGoogleSuccessReturnsTranslation() async throws {
        URLProtocolStub.setHandler(respond(200, body: "[[[\"Xin chào\",\"Hello\"]],null,\"en\"]"))

        let result = try await GoogleTranslator(session: session).translate(text: "Hello", from: .english, to: .vietnamese)
        XCTAssertEqual(result.text, "Xin chào")
        XCTAssertEqual(result.engineName, "Google Translate")
    }

    @MainActor
    func testGoogleUnauthorizedMapsToAuthentication() async {
        URLProtocolStub.setHandler(respond(401, body: "unauthorized"))

        do {
            _ = try await GoogleTranslator(session: session).translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected an authentication failure")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .authentication)
            XCTAssertEqual(error.details.httpStatus, 401)
            XCTAssertFalse(error.isRetryable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testGoogleRateLimitMapsToRateLimited() async {
        URLProtocolStub.setHandler(respond(429, body: "slow down"))

        do {
            _ = try await GoogleTranslator(session: session).translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected a rate limit failure")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .rateLimited)
            XCTAssertTrue(error.isRetryable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testGoogleTimeoutMapsToRetryableNetworkFailure() async {
        URLProtocolStub.setHandler(networkFailure(.timedOut))

        do {
            _ = try await GoogleTranslator(session: session).translate(text: "Hello", from: .english, to: .vietnamese)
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
    func testGoogleMalformedBodyMapsToInvalidResponse() async {
        URLProtocolStub.setHandler(respond(200, body: "{\"unexpected\": true}"))

        do {
            _ = try await GoogleTranslator(session: session).translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected an invalid response")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .invalidResponse)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testGoogleCancellationIsTypedAndNotRetryable() async {
        URLProtocolStub.setHandler(networkFailure(.cancelled))

        do {
            _ = try await GoogleTranslator(session: session).translate(text: "Hello", from: .english, to: .vietnamese)
            XCTFail("Expected cancellation")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .cancelled)
            XCTAssertFalse(error.isRetryable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
