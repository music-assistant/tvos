import Foundation

/// Anchor-based playback progress: the displayed position is always recomputed
/// from the last authoritative (elapsed, capturedAt) pair — never accumulated
/// by a local timer — so it cannot drift.
public struct ProgressAnchor: Sendable, Equatable {
    /// Elapsed seconds reported by the server.
    public var elapsed: Double
    /// Local time at which `elapsed` was captured.
    public var capturedAt: Date
    /// Playback speed in effect at the anchor.
    public var speed: Double
    public var isPlaying: Bool

    public init(elapsed: Double, capturedAt: Date, speed: Double = 1.0, isPlaying: Bool) {
        self.elapsed = elapsed
        self.capturedAt = capturedAt
        self.speed = speed
        self.isPlaying = isPlaying
    }

    /// Elapsed seconds at `now`, derived from the anchor.
    public func elapsed(at now: Date) -> Double {
        guard isPlaying else { return max(0, elapsed) }
        let delta = now.timeIntervalSince(capturedAt)
        return max(0, elapsed + max(0, delta) * speed)
    }

    /// Elapsed seconds clamped into the track duration (when known).
    public func displayElapsed(at now: Date, duration: Double?) -> Double {
        let value = elapsed(at: now)
        if let duration, duration > 0 {
            return min(value, duration)
        }
        return value
    }

    /// Fractional progress 0...1 when a duration is known.
    public func fraction(at now: Date, duration: Double?) -> Double? {
        guard let duration, duration > 0 else { return nil }
        return min(1, max(0, elapsed(at: now) / duration))
    }
}
