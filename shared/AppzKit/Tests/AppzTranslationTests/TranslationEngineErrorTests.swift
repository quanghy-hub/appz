import AppzTranslation
import AppzKitTestSupport
import Foundation
import XCTest

final class TranslationEngineErrorTests: XCTestCase {
    // MARK: HTTP status mapping

    func testHTTPStatusMapping() {
        XCTAssertEqual(
            TranslationEngineError.makeHTTPFailure(status: 401, engine: "Google Translate", domain: "GoogleTranslator").kind,
            .authentication
        )
        // Keyless engines (Google/MyMemory) have no credentials: 403 is a quota/
        // rate-limit problem, not an authentication failure.
        XCTAssertEqual(
            TranslationEngineError.makeHTTPFailure(status: 403, engine: "Google Translate", domain: "GoogleTranslator").kind,
            .rateLimited
        )
        XCTAssertEqual(
            TranslationEngineError.makeHTTPFailure(status: 403, engine: "Youdao Translate", domain: "YoudaoTranslator").kind,
            .authentication
        )
        XCTAssertEqual(
            TranslationEngineError.makeHTTPFailure(status: 408, engine: "Google Translate", domain: "GoogleTranslator").kind,
            .network
        )
        XCTAssertEqual(
            TranslationEngineError.makeHTTPFailure(status: 414, engine: "Google Translate", domain: "GoogleTranslator").kind,
            .textTooLong
        )
        XCTAssertFalse(
            TranslationEngineError.makeHTTPFailure(status: 414, engine: "Google Translate", domain: "GoogleTranslator").isRetryable
        )
        XCTAssertEqual(
            TranslationEngineError.makeHTTPFailure(status: 429, engine: "Google Translate", domain: "GoogleTranslator").kind,
            .rateLimited
        )
        XCTAssertEqual(
            TranslationEngineError.makeHTTPFailure(status: 503, engine: "Google Translate", domain: "GoogleTranslator").kind,
            .network
        )
        XCTAssertEqual(
            TranslationEngineError.makeHTTPFailure(status: 400, engine: "Google Translate", domain: "GoogleTranslator").kind,
            .invalidResponse
        )
    }

    func testHTTPFailureKeepsProviderIdentityAndStatus() {
        let error = TranslationEngineError.makeHTTPFailure(status: 429, engine: "Google Translate", domain: "GoogleTranslator")
        XCTAssertEqual(error.details.domain, "GoogleTranslator")
        XCTAssertEqual(error.details.engine, "Google Translate")
        XCTAssertEqual(error.details.code, 429)
        XCTAssertEqual(error.details.httpStatus, 429)
        XCTAssertTrue(error.isRetryable)
        XCTAssertFalse(error.isConfigurationProblem)
    }

    // MARK: Retryability (transient only)

    func testOnlyTransientFailuresAreRetryable() {
        let retryable = TranslationEngineError.allKinds.filter { kind in
            TranslationEngineError.make(kind: kind).isRetryable
        }
        XCTAssertEqual(Set(retryable), [.network, .rateLimited])
    }

    func testCancellationIsNeverRetryable() {
        let error = TranslationEngineError.make(kind: .cancelled)
        XCTAssertFalse(error.isRetryable)
        XCTAssertEqual(error.kind, .cancelled)
    }

    func testConfigurationIsDistinguishableFromEngineFailures() {
        let config = TranslationEngineError.makeConfiguration(
            engine: "Missing",
            domain: "TranslationManager",
            detail: "The selected engine 'Missing' isn't available."
        )
        XCTAssertTrue(config.isConfigurationProblem)
        XCTAssertTrue(config.kind.isConfigurationProblem)

        let engineFailure = TranslationEngineError.makeHTTPFailure(status: 500, engine: "Google Translate", domain: "GoogleTranslator")
        XCTAssertFalse(engineFailure.isConfigurationProblem)
        XCTAssertFalse(engineFailure.kind.isConfigurationProblem)
    }

    // MARK: Transport mapping

    func testURLErrorMapsToNetworkAndKeepsURLErrorCode() {
        let error = TranslationEngineError.makeTransportFailure(
            URLError(.timedOut),
            engine: "MyMemory Translate",
            domain: "MyMemoryTranslator"
        )
        guard case let .network(details) = error else {
            return XCTFail("Expected .network, got \(error)")
        }
        XCTAssertEqual(details.urlErrorCode, .timedOut)
        XCTAssertEqual(details.domain, "MyMemoryTranslator")
        XCTAssertTrue(error.isRetryable)
    }

    func testCancelledURLErrorMapsToCancelled() {
        let error = TranslationEngineError.makeTransportFailure(
            URLError(.cancelled),
            engine: "Google Translate",
            domain: "GoogleTranslator"
        )
        XCTAssertEqual(error.kind, .cancelled)
        XCTAssertFalse(error.isRetryable)
    }

    func testCancellationErrorMapsToCancelled() {
        let error = TranslationEngineError.makeTransportFailure(
            CancellationError(),
            engine: "Youdao Translate",
            domain: "YoudaoTranslator"
        )
        XCTAssertEqual(error.kind, .cancelled)
    }

    // MARK: Messages

    func testProviderMessageIsPreservedVerbatim() {
        let error = TranslationEngineError.makeRateLimited(
            engine: "MyMemory Translate",
            domain: "MyMemoryTranslator",
            detail: "Quota exceeded",
            code: 403
        )
        XCTAssertEqual(error.localizedDescription, "Quota exceeded")
        XCTAssertEqual(error.errorDescription, "Quota exceeded")
        XCTAssertTrue(error.userFacingMessage.hasPrefix("Quota exceeded"))
        XCTAssertTrue(error.userFacingMessage.count > "Quota exceeded".count, "UI copy must add an action")
    }

    func testDefaultMessagesAreActionableForEveryKind() {
        for kind in TranslationEngineError.allKinds where kind != .cancelled {
            let error = TranslationEngineError.make(kind: kind)
            let suggestion = error.recoverySuggestion
            XCTAssertNotNil(suggestion, "\(kind) must suggest a next step")
            XCTAssertFalse(error.userFacingMessage.isEmpty)
            XCTAssertTrue(
                error.userFacingMessage.contains(suggestion ?? ""),
                "\(kind) user facing message must contain the suggestion"
            )
        }
    }

    func testEnrichedForDisplayKeepsKindAndAddsAction() {
        let raw = TranslationEngineError.makeHTTPFailure(status: 429, engine: "Google Translate", domain: "GoogleTranslator")
        let enriched = raw.enrichedForDisplay()

        XCTAssertEqual(enriched.kind, raw.kind)
        XCTAssertEqual(enriched.details.code, raw.details.code)
        XCTAssertEqual(enriched.details.domain, raw.details.domain)
        XCTAssertEqual(enriched.localizedDescription, enriched.userFacingMessage)
        XCTAssertTrue(enriched.localizedDescription.contains("retry"))
    }

    // MARK: NSError bridging

    func testBridgesToStaticNSErrorDomainWithProviderDetails() {
        let error = TranslationEngineError.makeAuthenticationFailure(
            engine: "Youdao Translate",
            domain: "YoudaoTranslator",
            detail: "Youdao API error 108: invalid App ID.",
            code: 500
        )
        let nsError = error as NSError
        XCTAssertEqual(nsError.domain, TranslationEngineError.errorDomain)
        XCTAssertEqual(nsError.code, 500)
        XCTAssertEqual(nsError.userInfo[TranslationEngineError.providerDomainKey] as? String, "YoudaoTranslator")
        XCTAssertEqual(nsError.userInfo[TranslationEngineError.kindKey] as? String, "authentication")
        XCTAssertEqual(nsError.userInfo[TranslationEngineError.engineKey] as? String, "Youdao Translate")
        XCTAssertNotNil(nsError.userInfo[NSLocalizedRecoverySuggestionErrorKey])
    }

    // MARK: Offline provider mapping

    func testOfflineErrorsMapToUnsupportedLanguage() {
        XCTAssertEqual(
            OfflineTranslationError.pairNotSupported.engineError(engine: "Offline phrasebook", domain: "OfflineTranslator").kind,
            .unsupportedLanguage
        )
        XCTAssertEqual(
            OfflineTranslationError.notAvailable.engineError(engine: "Offline phrasebook", domain: "OfflineTranslator").kind,
            .unsupportedLanguage
        )
    }
}

extension TranslationEngineError {
    /// Every kind, for exhaustive policy tests.
    static var allKinds: [TranslationErrorKind] {
        TranslationErrorKind.allCases
    }

}
