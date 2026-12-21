import Foundation
import Testing

@testable import MusicAssistantKit

/// A device whose monotonic and wall clocks move only when the test says so.
final class FakeDevice: @unchecked Sendable {
    private let lock = NSLock()
    private var monotonicSeconds: TimeInterval = 1_000
    private var wallSeconds: TimeInterval = 1_753_221_000

    var monotonic: TimeInterval { lock.withLock { monotonicSeconds } }
    var wall: TimeInterval { lock.withLock { wallSeconds } }

    /// Let `seconds` pass.
    func advance(_ seconds: TimeInterval) {
        lock.withLock {
            monotonicSeconds += seconds
            wallSeconds += seconds
        }
    }

    /// Correct the wall clock alone, as a time sync on the device would.
    func stepWallClock(by seconds: TimeInterval) {
        lock.withLock { wallSeconds += seconds }
    }

    /// A server clock on this device. By default a probe's timeout waits until
    /// it is cancelled and every other delay passes at once.
    func clock(
        sleeper: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            if seconds == ServerClock.probeTimeout {
                try await Task.sleep(for: .seconds(3600))
            }
        }
    ) -> ServerClock {
        ServerClock(
            monotonic: { self.monotonic },
            wallClock: { Date(timeIntervalSince1970: self.wall) },
            sleeper: sleeper
        )
    }
}

/// Counts calls from a `@Sendable` closure and remembers a value per call.
final class CallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []

    var count: Int { lock.withLock { values.count } }
    var recorded: [Double] { lock.withLock { values } }

    /// Record `value` and return the 0-based number of this call.
    @discardableResult
    func record(_ value: Double = 0) -> Int {
        lock.withLock {
            values.append(value)
            return values.count - 1
        }
    }
}

@Suite("Server clock")
struct ServerClockTests {
    /// How far the fake server's clock runs ahead of the device's.
    private static let serverAhead: TimeInterval = 30

    @Test("without an estimate the device clock is used")
    func fallsBackToDeviceClock() async {
        let device = FakeDevice()
        let clock = device.clock()
        #expect(clock.offset == 0)
        struct Unknown: Error {}
        await clock.runBurst(size: 3) { throw Unknown() }
        #expect(clock.offset == 0)
    }

    @Test("the server's reading counts for the middle of the round trip")
    func estimatesFromRoundTrip() async {
        let device = FakeDevice()
        let clock = device.clock()
        await clock.runBurst(size: 1) {
            device.advance(0.1)
            let serverTime = device.wall + Self.serverAhead
            device.advance(0.1)
            return serverTime
        }
        #expect(abs(clock.offset - Self.serverAhead) < 1e-6)
        device.advance(120)
        #expect(abs(clock.offset - Self.serverAhead) < 1e-6)
    }

    @Test("a correction of the device clock does not move the server time")
    func survivesDeviceClockStep() async {
        let device = FakeDevice()
        let clock = device.clock()
        await clock.runBurst(size: 1) { device.wall + Self.serverAhead }
        let serverNow = device.wall + clock.offset
        device.stepWallClock(by: -7)
        #expect(abs(device.wall + clock.offset - serverNow) < 1e-6)
    }

    @Test("the fastest round trip of a burst wins, and the first answer counts at once")
    func fastestRoundTripWins() async {
        let device = FakeDevice()
        let clock = device.clock()
        let roundTrips: [TimeInterval] = [0.6, 0.1, 0.4]
        let calls = CallLog()
        let offsetsSeen = CallLog()
        await clock.runBurst(size: roundTrips.count) {
            offsetsSeen.record(clock.offset)
            // The server reads its clock on arrival; the whole delay is on the way back,
            // so a slower round trip gives a worse estimate.
            let serverTime = device.wall + Self.serverAhead
            device.advance(roundTrips[calls.record()])
            return serverTime
        }
        // Each estimate is off by half its round trip.
        #expect(abs(offsetsSeen.recorded[1] - (Self.serverAhead - 0.3)) < 1e-6)
        #expect(abs(clock.offset - (Self.serverAhead - 0.05)) < 1e-6)
    }

    @Test("a probe that never answers times out and the burst goes on")
    func unansweredProbeTimesOut() async {
        let device = FakeDevice()
        let clock = device.clock { seconds in
            if seconds == ServerClock.probeTimeout {
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        let calls = CallLog()
        let offsetsSeen = CallLog()
        await clock.runBurst(size: 2) {
            if calls.record() == 0 {
                try await Task.sleep(for: .seconds(3600))
            }
            offsetsSeen.record(clock.offset)
            return device.wall + Self.serverAhead
        }
        #expect(offsetsSeen.recorded == [0])
        #expect(abs(clock.offset - Self.serverAhead) < 1e-6)
    }

    @Test("start probes in a burst, stop keeps the estimate, a restart refreshes it")
    func startAndStop() async {
        let device = FakeDevice()
        // Spacing passes at once; the timeout and the refresh wait until cancelled.
        let clock = device.clock { seconds in
            if seconds != ServerClock.probeSpacing {
                try await Task.sleep(for: .seconds(3600))
            }
        }
        let calls = CallLog()
        let probe: ServerClock.Probe = {
            calls.record()
            return device.wall + Self.serverAhead
        }
        clock.start(probe: probe)
        await waitUntil { calls.count == ServerClock.initialBurstSize }
        #expect(abs(clock.offset - Self.serverAhead) < 1e-6)
        clock.stop()
        #expect(abs(clock.offset - Self.serverAhead) < 1e-6)

        clock.start(probe: probe)
        let expected = ServerClock.initialBurstSize + ServerClock.refreshBurstSize
        await waitUntil { calls.count == expected }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(calls.count == expected)
        clock.stop()
    }

    private func waitUntil(
        _ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        for _ in 0..<200 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("timed out", sourceLocation: sourceLocation)
    }
}
