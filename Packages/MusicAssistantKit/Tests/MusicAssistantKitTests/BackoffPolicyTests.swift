import Foundation
import Testing

@testable import MusicAssistantKit

/// Deterministic RNG for jitter tests.
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        // SplitMix64
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite("Reconnect backoff policy")
struct BackoffPolicyTests {
    let policy = BackoffPolicy.reconnect

    @Test("base delays grow exponentially and cap at the maximum")
    func baseGrowth() {
        #expect(policy.baseDelay(forAttempt: 0) == 1)
        #expect(policy.baseDelay(forAttempt: 1) == 2)
        #expect(policy.baseDelay(forAttempt: 2) == 4)
        #expect(policy.baseDelay(forAttempt: 5) == 32)
        #expect(policy.baseDelay(forAttempt: 6) == 60)
        #expect(policy.baseDelay(forAttempt: 50) == 60)
    }

    @Test("jittered delays stay within the policy bounds for many attempts")
    func jitterBounds() {
        var rng = SeededRNG(seed: 42)
        for attempt in 0..<40 {
            let delay = policy.delay(forAttempt: attempt, using: &rng)
            let base = policy.baseDelay(forAttempt: attempt)
            #expect(delay >= max(policy.minimumDelay, base * (1 - policy.jitterFraction)))
            #expect(delay <= base * (1 + policy.jitterFraction))
            #expect(delay <= policy.maxDelay * (1 + policy.jitterFraction))
        }
    }

    @Test("seeded RNG makes delays deterministic")
    func deterministic() {
        var first = SeededRNG(seed: 7)
        var second = SeededRNG(seed: 7)
        for attempt in 0..<10 {
            #expect(
                policy.delay(forAttempt: attempt, using: &first)
                    == policy.delay(forAttempt: attempt, using: &second)
            )
        }
    }

    @Test("zero jitter returns the exact base delay")
    func zeroJitter() {
        let plain = BackoffPolicy(initial: 1, maxDelay: 60, multiplier: 2, jitterFraction: 0)
        var rng = SeededRNG(seed: 1)
        #expect(plain.delay(forAttempt: 3, using: &rng) == 8)
    }

    @Test("negative attempts clamp to the initial delay")
    func negativeAttempt() {
        #expect(policy.baseDelay(forAttempt: -3) == policy.initial)
    }
}
