import Foundation

/// Bounded retry configuration for transient translation failures.
///
/// Only `TranslationEngineError.isRetryable` failures (network / rate limited) are retried;
/// cancellation, configuration, authentication and unsupported-language failures are terminal.
public struct TranslationRetryPolicy: Equatable, Sendable {
    /// Total attempts including the first one. `1` disables retrying.
    public var maxAttempts: Int
    public var initialDelay: Duration
    public var multiplier: Double
    public var maximumDelay: Duration

    public init(
        maxAttempts: Int = 3,
        initialDelay: Duration = .milliseconds(400),
        multiplier: Double = 2,
        maximumDelay: Duration = .seconds(4)
    ) {
        self.maxAttempts = max(1, maxAttempts)
        self.initialDelay = initialDelay
        self.multiplier = max(1, multiplier)
        self.maximumDelay = maximumDelay
    }

    public static let `default` = TranslationRetryPolicy()

    /// No retrying: a single attempt.
    public static let none = TranslationRetryPolicy(maxAttempts: 1)

    /// Delay to wait after `failedAttempt` (1-based) before attempting again.
    public func delay(afterFailedAttempt failedAttempt: Int) -> Duration? {
        guard failedAttempt >= 1, failedAttempt < maxAttempts else { return nil }
        var delay = initialDelay
        for _ in 1 ..< failedAttempt {
            delay = Self.scale(delay, by: multiplier)
        }
        return min(delay, maximumDelay)
    }

    private static func scale(_ duration: Duration, by factor: Double) -> Duration {
        let components = duration.components
        let nanoseconds = components.seconds * 1_000_000_000 + components.attoseconds / 1_000_000_000
        return .nanoseconds(Int64(Double(nanoseconds) * factor))
    }
}

/// Runs an operation with bounded, backoff-based retries for transient failures.
///
/// The sleeper is injectable so tests can assert the backoff schedule without real sleeps.
/// `run` is `@MainActor` because providers are main-actor isolated; sleeping still suspends.
public struct TranslationRetrier: Sendable {
    public typealias Sleeper = @Sendable (Duration) async throws -> Void

    public let policy: TranslationRetryPolicy
    private let sleeper: Sleeper

    public init(
        policy: TranslationRetryPolicy = .default,
        sleeper: @escaping Sleeper = { try await Task.sleep(for: $0) }
    ) {
        self.policy = policy
        self.sleeper = sleeper
    }

    /// - Parameter operation: Must map provider failures onto `TranslationEngineError`
    ///   so retryability can be judged.
    @MainActor
    public func run<T>(_ operation: () async throws -> T) async throws -> T {
        var attempt = 1
        while true {
            try Task.checkCancellation()
            do {
                return try await operation()
            } catch let error as TranslationEngineError where error.isRetryable {
                guard let delay = policy.delay(afterFailedAttempt: attempt) else { throw error }
                try await sleeper(delay)
                attempt += 1
            }
        }
    }
}
