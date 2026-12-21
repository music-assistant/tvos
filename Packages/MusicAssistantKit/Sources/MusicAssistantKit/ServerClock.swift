import Foundation

/// The server's clock, estimated from round trips of the `time` command.
///
/// The server hands out absolute timestamps on its own clock, such as a queue's
/// `elapsed_time_last_updated` or a quiz deadline. `offset` turns them into
/// moments on this device's clock, also when the two clocks disagree. Without an
/// estimate (before the first answer, or when the server does not answer) the
/// offset is zero, so the device clock is used as is.
public final class ServerClock: @unchecked Sendable {
    /// Reads the server clock, returning its UTC timestamp in seconds.
    public typealias Probe = @Sendable () async throws -> Double

    static let initialBurstSize = 5
    static let refreshBurstSize = 3
    static let probeSpacing: TimeInterval = 0.2
    static let refreshInterval: TimeInterval = 60
    // A probe sent as the connection drops may never be answered; without a
    // deadline it would stall every later refresh.
    static let probeTimeout: TimeInterval = 2

    private let monotonic: @Sendable () -> TimeInterval
    private let wallClock: @Sendable () -> Date
    private let sleeper: @Sendable (TimeInterval) async throws -> Void
    private let lock = NSLock()
    private var anchor: Anchor?
    private var syncTask: Task<Void, Never>?

    /// Create a clock without an estimate.
    ///
    /// - Parameters:
    ///   - monotonic: seconds on a clock that a correction of the device clock
    ///     does not move; injectable for tests.
    ///   - wallClock: the device clock; injectable for tests.
    ///   - sleeper: delay primitive; injectable for tests.
    public init(
        monotonic: @escaping @Sendable () -> TimeInterval = {
            // Keeps counting while the device sleeps, unlike `systemUptime`.
            Double(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000
        },
        wallClock: @escaping @Sendable () -> Date = { Date() },
        sleeper: @escaping @Sendable (TimeInterval) async throws -> Void = {
            try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000))
        }
    ) {
        self.monotonic = monotonic
        self.wallClock = wallClock
        self.sleeper = sleeper
    }

    /// The server clock minus this device's clock, in seconds; zero without an
    /// estimate. Subtract it from a server timestamp to get device time.
    public var offset: TimeInterval {
        guard let anchor = lock.withLock({ anchor }) else { return 0 }
        let serverNow = anchor.serverTime + (monotonic() - anchor.monotonicTime)
        return serverNow - wallClock().timeIntervalSince1970
    }

    /// Start estimating with `probe`: a burst of probes right away, then a
    /// smaller one every minute until `stop()`. An earlier estimate stays in use
    /// until an answer replaces it.
    public func start(probe: @escaping Probe) {
        let task = Task { [weak self] in
            guard let self else { return }
            await self.sync(probe: probe)
        }
        let previous = lock.withLock { () -> Task<Void, Never>? in
            defer { syncTask = task }
            return syncTask
        }
        previous?.cancel()
    }

    /// Stop probing, keeping the estimate.
    public func stop() {
        let task = lock.withLock { () -> Task<Void, Never>? in
            defer { syncTask = nil }
            return syncTask
        }
        task?.cancel()
    }

    /// Probe `size` times, `probeSpacing` apart. Every answer with a faster
    /// round trip than the earlier ones of the burst becomes the estimate.
    func runBurst(size: Int, probe: @escaping Probe) async {
        var bestUncertainty = TimeInterval.infinity
        for index in 0..<size {
            if index > 0 {
                do { try await sleeper(Self.probeSpacing) } catch { return }
            }
            let sample = await takeSample(probe)
            // A stopped burst must not publish an answer from a connection that is gone.
            guard !Task.isCancelled else { return }
            guard let sample, sample.uncertainty < bestUncertainty else { continue }
            bestUncertainty = sample.uncertainty
            lock.withLock { anchor = sample }
        }
    }

    // MARK: - Private

    private struct Anchor {
        /// Monotonic reading the server time is attributed to.
        let monotonicTime: TimeInterval
        /// Server clock (UTC seconds) at `monotonicTime`.
        let serverTime: TimeInterval
        /// Half the round trip: the most this anchor can be off.
        let uncertainty: TimeInterval
    }

    private func sync(probe: @escaping Probe) async {
        let hasEstimate = lock.withLock { anchor != nil }
        await runBurst(
            size: hasEstimate ? Self.refreshBurstSize : Self.initialBurstSize, probe: probe
        )
        while !Task.isCancelled {
            do { try await sleeper(Self.refreshInterval) } catch { return }
            await runBurst(size: Self.refreshBurstSize, probe: probe)
        }
    }

    private func takeSample(_ probe: @escaping Probe) async -> Anchor? {
        let sentAt = monotonic()
        let serverTime = await answer(of: probe)
        let receivedAt = monotonic()
        guard let serverTime, serverTime.isFinite else { return nil }
        // The server read its clock somewhere during the round trip: the middle
        // is the best guess, off by at most half the round trip.
        return Anchor(
            monotonicTime: (sentAt + receivedAt) / 2,
            serverTime: serverTime,
            uncertainty: (receivedAt - sentAt) / 2
        )
    }

    /// The probe's answer, or nil when it fails or does not answer in time.
    private func answer(of probe: @escaping Probe) async -> Double? {
        let sleeper = self.sleeper
        return await withCheckedContinuation { continuation in
            let first = FirstAnswer(continuation)
            let timeout = Task {
                try? await sleeper(Self.probeTimeout)
                first.resume(with: nil)
            }
            Task {
                let value = try? await probe()
                timeout.cancel()
                first.resume(with: value)
            }
        }
    }
}

/// Resumes a continuation with the first value it is given and ignores the rest.
private final class FirstAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Double?, Never>?

    init(_ continuation: CheckedContinuation<Double?, Never>) {
        self.continuation = continuation
    }

    func resume(with value: Double?) {
        let continuation = lock.withLock { () -> CheckedContinuation<Double?, Never>? in
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(returning: value)
    }
}
