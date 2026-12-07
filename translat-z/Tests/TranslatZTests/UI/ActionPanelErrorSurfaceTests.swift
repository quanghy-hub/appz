import AppKit
import AppzTranslation
import XCTest

/// The action panel must never swallow a failure: every non-cancellation error maps to
/// a user visible, actionable, English message with an explicit retry decision.
final class ActionPanelErrorSurfaceTests: XCTestCase {
    func testCancellationIsNotSurfacedAsAnError() {
        XCTAssertNil(ActionPanelErrorPresenter.presentation(for: CancellationError()))
        XCTAssertNil(ActionPanelErrorPresenter.presentation(for: URLError(.cancelled)))
        XCTAssertNil(
            ActionPanelErrorPresenter.presentation(
                for: TranslationEngineError.makeCancelled(engine: "Google Translate", domain: "GoogleTranslator")
            )
        )
    }

    func testImageEncodingFailureIsReportedWithoutRetry() throws {
        let presentation = try XCTUnwrap(ActionPanelErrorPresenter.presentation(for: ActionPanelError.imageEncodingFailed))
        XCTAssertFalse(presentation.canRetry)
        XCTAssertTrue(presentation.text.contains("image"))
        XCTAssertTrue(presentation.text.contains("Copy"))
    }

    func testDownloadsUnavailableFailureIsRetryable() throws {
        let presentation = try XCTUnwrap(ActionPanelErrorPresenter.presentation(for: ActionPanelError.downloadsDirectoryUnavailable))
        XCTAssertTrue(presentation.canRetry)
        XCTAssertTrue(presentation.text.contains("Downloads"))
        XCTAssertTrue(presentation.text.contains("retry"))
    }

    func testOCRFailureIsActionableAndRetryable() throws {
        let error = NSError(domain: "OCRManager", code: 400, userInfo: [NSLocalizedDescriptionKey: L10n.string("capture.ocr.imageUnreadable")])
        let presentation = try XCTUnwrap(ActionPanelErrorPresenter.presentation(for: error))
        XCTAssertTrue(presentation.canRetry)
        XCTAssertTrue(presentation.text.contains("screenshot"))
        XCTAssertTrue(presentation.text.contains("retry"))
    }

    func testVisionFailureIsActionableAndRetryable() throws {
        let error = NSError(domain: "com.apple.Vision", code: 1, userInfo: [NSLocalizedDescriptionKey: "No text"])
        let presentation = try XCTUnwrap(ActionPanelErrorPresenter.presentation(for: error))
        XCTAssertTrue(presentation.canRetry)
        XCTAssertTrue(presentation.text.contains("No readable text"))
    }

    func testAuthenticationFailureTellsTheUserWhereToFixIt() throws {
        let error = TranslationEngineError.makeAuthenticationFailure(
            engine: "Youdao Translate",
            domain: "YoudaoTranslator",
            detail: "Youdao API error 108: invalid App ID.",
            code: 500
        )
        let presentation = try XCTUnwrap(ActionPanelErrorPresenter.presentation(for: error))
        XCTAssertTrue(presentation.canRetry, "Retrying after fixing credentials must be possible")
        XCTAssertTrue(presentation.text.contains("Settings"), presentation.text)
    }

    func testRetryableTranslationFailuresExposeRetry() throws {
        let network = try XCTUnwrap(
            ActionPanelErrorPresenter.presentation(
                for: TranslationEngineError.makeHTTPFailure(status: 503, engine: "Google Translate", domain: "GoogleTranslator")
            )
        )
        XCTAssertTrue(network.canRetry)

        let unsupported = try XCTUnwrap(
            ActionPanelErrorPresenter.presentation(
                for: TranslationEngineError.makeUnsupportedLanguage(engine: "Google Translate", domain: "GoogleTranslator", detail: "ja")
            )
        )
        XCTAssertFalse(unsupported.canRetry, "Retrying won't fix an unsupported language")
    }

    func testUnknownErrorsFallBackToLocalizedDescriptionPlusAction() throws {
        let error = NSError(domain: "UnexpectedDomain", code: 1, userInfo: [NSLocalizedDescriptionKey: "Something odd happened"])
        let presentation = try XCTUnwrap(ActionPanelErrorPresenter.presentation(for: error))
        XCTAssertTrue(presentation.text.contains("Something odd happened"))
        XCTAssertTrue(presentation.text.contains("Retry"))
        XCTAssertTrue(presentation.canRetry)
    }

    func testEmptyLocalizedDescriptionStillProducesActionableCopy() throws {
        let error = NSError(domain: "SilentDomain", code: 0, userInfo: nil)
        let presentation = try XCTUnwrap(ActionPanelErrorPresenter.presentation(for: error))
        XCTAssertFalse(presentation.text.isEmpty)
        XCTAssertTrue(presentation.canRetry)
    }
}
