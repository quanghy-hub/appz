import AppzTranslation
import Foundation
import XCTest

@MainActor
final class TranslationRetryPolicyTests: XCTestCase {
    // MARK: Backoff schedule

    func testDefaultPolicyIsBoundedAndBacksOff() {
        let policy = TranslationRetryPolicy.default
        XCTAssertEqual(policy.maxAttempts, 3)
        XCTAssertEqual(policy.delay(afterFailedAttempt: 1), .milliseconds(400))
        XCTAssertEqual(policy.delay(afterFailedAttempt: 2), .milliseconds(800))
        XCTAssertNil(policy.delay(afterFailedAttempt: 3), "No delay once attempts are exhausted")
    }

    func testBackoffIsCappedByMaximumDelay() {
        let policy = TranslationRetryPolicy(maxAttempts: 6, initialDelay: .milliseconds(500), multiplier: 3, maximumDelay: .seconds(1))
        let delays = (1 ... 5).compactMap { policy.delay(afterFailedAttempt: $0) }
        XCTAssertEqual(delays, [.milliseconds(500), .seconds(1), .seconds(1), .seconds(1), .seconds(1)])
    }

    func testSingleAttemptPolicyHasNoDelay() {
        XCTAssertNil(TranslationRetryPolicy.none.delay(afterFailedAttempt: 1))
    }

    // MARK: Retrier behaviour (no real sleeps: sleeper records the schedule)

    func testTransientFailuresAreRetriedThenSucceed() async throws {
        let recorder = SleepRecorder()
        // Constant random 0.5 makes jitter a no-op (factor 1.0) for exact assertions.
        let retrier = TranslationRetrier(policy: .default, sleeper: { duration in await recorder.record(duration) }, random: { 0.5 })
        let counter = AttemptCounter()
        let value = try await retrier.run {
            if await counter.next() < 3 {
                throw TranslationEngineError.makeHTTPFailure(status: 503, engine: "Google Translate", domain: "GoogleTranslator")
            }
            return "ok"
        }

        let attempts = await counter.value
        let delays = await recorder.durations
        XCTAssertEqual(value, "ok")
        XCTAssertEqual(attempts, 3)
        XCTAssertEqual(delays, [.milliseconds(400), .milliseconds(800)])
    }

    func testAttemptsAreBounded() async {
        let counter = AttemptCounter()
        let retrier = TranslationRetrier(policy: .default, sleeper: { _ in })
        do {
            _ = try await retrier.run { () -> String in
                _ = await counter.next()
                throw TranslationEngineError.makeRateLimited(
                    engine: "MyMemory Translate",
                    domain: "MyMemoryTranslator",
                    detail: "Quota exceeded"
                )
            }
            XCTFail("Expected the rate limit failure to be thrown")
        } catch let error as TranslationEngineError {
            let attempts = await counter.value
            XCTAssertEqual(error.kind, .rateLimited)
            XCTAssertEqual(attempts, TranslationRetryPolicy.default.maxAttempts)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testCancellationIsNotRetried() async {
        let counter = AttemptCounter()
        let recorder = SleepRecorder()
        let retrier = TranslationRetrier(policy: .default, sleeper: { duration in await recorder.record(duration) })
        do {
            _ = try await retrier.run { () -> String in
                _ = await counter.next()
                throw TranslationEngineError.makeCancelled(engine: "Google Translate", domain: "GoogleTranslator")
            }
            XCTFail("Expected cancellation to be thrown")
        } catch let error as TranslationEngineError {
            let attempts = await counter.value
            let delays = await recorder.durations
            XCTAssertEqual(error.kind, .cancelled)
            XCTAssertEqual(attempts, 1, "Cancellation must never be retried")
            XCTAssertTrue(delays.isEmpty)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testNonRetryableFailuresAreNotRetried() async {
        let nonRetryable: [TranslationEngineError] = [
            .makeAuthenticationFailure(engine: "Youdao Translate", domain: "YoudaoTranslator", detail: "bad key"),
            .makeUnsupportedLanguage(engine: "Google Translate", domain: "GoogleTranslator", detail: "ja"),
            .makeInvalidResponse(engine: "Google Translate", domain: "GoogleTranslator"),
            .makeConfiguration(engine: "Missing", domain: "TranslationManager", detail: "missing")
        ]

        for error in nonRetryable {
            let counter = AttemptCounter()
            let retrier = TranslationRetrier(policy: .default, sleeper: { _ in })
            do {
                _ = try await retrier.run { () -> String in
                    _ = await counter.next()
                    throw error
                }
                XCTFail("Expected \(error.kind) to be thrown")
            } catch let thrown as TranslationEngineError {
                let attempts = await counter.value
                XCTAssertEqual(thrown.kind, error.kind)
                XCTAssertEqual(attempts, 1, "\(error.kind) must not be retried")
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testCancelledSleepStopsRetrying() async {
        let counter = AttemptCounter()
        let retrier = TranslationRetrier(policy: .default, sleeper: { _ in throw CancellationError() })
        do {
            _ = try await retrier.run { () -> String in
                _ = await counter.next()
                throw TranslationEngineError.makeHTTPFailure(status: 500, engine: "Google Translate", domain: "GoogleTranslator")
            }
            XCTFail("Expected cancellation to be thrown")
        } catch is CancellationError {
            let attempts = await counter.value
            XCTAssertEqual(attempts, 1)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

// MARK: - Helpers

private actor SleepRecorder {
    private(set) var durations: [Duration] = []

    func record(_ duration: Duration) {
        durations.append(duration)
    }
}

private actor AttemptCounter {
    private(set) var value = 0

    @discardableResult
    func next() -> Int {
        value += 1
        return value
    }
}
