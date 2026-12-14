import Foundation

/// Bounded retry configuration for transient translation failures.
///
/// Only `TranslationEngineError.isRetryable` failures (network / rate limited) are retried;
/// cancellation, configuration, authentication and unsupported-language failures are terminal.
/// The manager shares one `maximumTotalDuration` deadline across the whole fallback chain,
/// so per-engine retries can never stretch a translation past the global budget.
public struct TranslationRetryPolicy: Equatable, Sendable {
    /// Total attempts including the first one, per engine. `1` disables retrying.
    public var maxAttempts: Int
    public var initialDelay: Duration
    public var multiplier: Double
    public var maximumDelay: Duration
    /// Global wall-clock budget for one whole translation (all engines, chunks and sleeps).
    public var maximumTotalDuration: Duration
    /// Backoff jitter as a fraction of the base delay (0.2 = ±20%). `0` disables jitter.
    public var jitterFraction: Double

    public init(
        maxAttempts: Int = 3,
        initialDelay: Duration = .milliseconds(400),
        multiplier: Double = 2,
        maximumDelay: Duration = .seconds(4),
        maximumTotalDuration: Duration = .seconds(25),
        jitterFraction: Double = 0.2
    ) {
        self.maxAttempts = max(1, maxAttempts)
        self.initialDelay = initialDelay
        self.multiplier = max(1, multiplier)
        self.maximumDelay = maximumDelay
        self.maximumTotalDuration = maximumTotalDuration
        self.jitterFraction = min(1, max(0, jitterFraction))
    }

    public static let `default` = TranslationRetryPolicy()

    /// No retrying: a single attempt.
    public static let none = TranslationRetryPolicy(maxAttempts: 1)

    /// Base (unjittered) delay to wait after `failedAttempt` (1-based) before attempting again.
    /// `TranslationRetrier` applies jitter and any server `Retry-After` on top of this.
    public func delay(afterFailedAttempt failedAttempt: Int) -> Duration? {
        guard failedAttempt >= 1, failedAttempt < maxAttempts else { return nil }
        var delay = initialDelay
        for _ in 1 ..< failedAttempt {
            delay = Self.scale(delay, by: multiplier)
        }
        return min(delay, maximumDelay)
    }

    /// Jittered delay: base scaled by `1 ± jitterFraction` using `random` in `0...1`.
    public func jitteredDelay(_ base: Duration, random: Double) -> Duration {
        guard jitterFraction > 0 else { return base }
        let clamped = min(1, max(0, random))
        let factor = 1 + (clamped * 2 - 1) * jitterFraction
        return Self.scale(base, by: factor)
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
    /// Random source in `0...1` used for backoff jitter; injectable for deterministic tests.
    public typealias RandomSource = @Sendable () -> Double

    public let policy: TranslationRetryPolicy
    private let sleeper: Sleeper
    private let random: RandomSource

    public init(
        policy: TranslationRetryPolicy = .default,
        sleeper: @escaping Sleeper = { try await Task.sleep(for: $0) },
        random: @escaping RandomSource = { Double.random(in: 0 ... 1) }
    ) {
        self.policy = policy
        self.sleeper = sleeper
        self.random = random
    }

    /// - Parameter operation: Must map provider failures onto `TranslationEngineError`
    ///   so retryability can be judged.
    /// - Parameter deadline: Shared global deadline for the whole fallback chain. When
    ///   `nil`, this run gets its own `policy.maximumTotalDuration` budget. A retry whose
    ///   delay would cross the deadline is not slept through — the last error is thrown
    ///   immediately so the manager can fall back (or surface) within budget.
    @MainActor
    public func run<T>(
        _ operation: () async throws -> T,
        deadline: ContinuousClock.Instant? = nil
    ) async throws -> T {
        let deadline = deadline ?? ContinuousClock.now.advanced(by: policy.maximumTotalDuration)
        var attempt = 1
        while true {
            try Task.checkCancellation()
            do {
                return try await operation()
            } catch let error as TranslationEngineError where error.isRetryable {
                guard let baseDelay = policy.delay(afterFailedAttempt: attempt) else { throw error }
                var delay = policy.jitteredDelay(baseDelay, random: random())
                // Honor a server-supplied Retry-After (HTTP 429): never retry sooner.
                if let retryAfter = error.details.retryAfter {
                    delay = max(delay, retryAfter)
                }
                guard ContinuousClock.now.advanced(by: delay) <= deadline else { throw error }
                try await sleeper(delay)
                attempt += 1
            }
        }
    }
}
