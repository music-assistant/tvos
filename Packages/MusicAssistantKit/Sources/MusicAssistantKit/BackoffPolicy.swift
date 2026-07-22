import Foundation

/// Bounded exponential backoff with jitter for reconnect scheduling.
///
/// Delays grow as `initial * multiplier^attempt`, capped at `maxDelay`, with a
/// symmetric jitter of +/- `jitterFraction * base` applied afterwards. The result
/// is always within `[minimumDelay, maxDelay * (1 + jitterFraction)]`.
public struct BackoffPolicy: Sendable, Equatable {
    public let initial: TimeInterval
    public let maxDelay: TimeInterval
    public let multiplier: Double
    public let jitterFraction: Double
    public let minimumDelay: TimeInterval

    /// Default reconnect policy: 1s doubling to 60s with 25% jitter.
    public static let reconnect = BackoffPolicy(
        initial: 1.0, maxDelay: 60.0, multiplier: 2.0, jitterFraction: 0.25
    )

    /// Create a policy; see the type documentation for the delay formula.
    public init(
        initial: TimeInterval,
        maxDelay: TimeInterval,
        multiplier: Double = 2.0,
        jitterFraction: Double = 0.25,
        minimumDelay: TimeInterval = 0.5
    ) {
        self.initial = initial
        self.maxDelay = maxDelay
        self.multiplier = multiplier
        self.jitterFraction = jitterFraction
        self.minimumDelay = minimumDelay
    }

    /// Base (jitter-free) delay for a 0-based attempt number.
    public func baseDelay(forAttempt attempt: Int) -> TimeInterval {
        let exponent = Double(max(0, attempt))
        let raw = initial * pow(multiplier, exponent)
        return min(maxDelay, raw)
    }

    /// Jittered delay for a 0-based attempt number, deterministic for a seeded RNG.
    public func delay(forAttempt attempt: Int, using rng: inout some RandomNumberGenerator)
        -> TimeInterval
    {
        let base = baseDelay(forAttempt: attempt)
        guard jitterFraction > 0 else { return max(minimumDelay, base) }
        let jitter = Double.random(in: -jitterFraction...jitterFraction, using: &rng)
        return max(minimumDelay, base * (1 + jitter))
    }

    /// Jittered delay using the system RNG.
    public func delay(forAttempt attempt: Int) -> TimeInterval {
        var rng = SystemRandomNumberGenerator()
        return delay(forAttempt: attempt, using: &rng)
    }
}
