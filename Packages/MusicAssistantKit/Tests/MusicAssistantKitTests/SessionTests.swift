import Foundation
import Testing

@testable import MusicAssistantKit

struct FakeAuthenticator: MAAuthenticating {
    var outcome: AuthOutcome = AuthOutcome(mode: .guest, token: "guest-jwt")
    var error: MAAuthPermanentError?

    func authenticate(
        connection: any MACommandSending, serverInfo: ServerInfo
    ) async throws -> AuthOutcome {
        if let error { throw error }
        return outcome
    }
}

/// An authenticator that succeeds only once `release()` is called.
actor GatedAuthenticator: MAAuthenticating {
    private var waiter: CheckedContinuation<Void, Never>?

    /// Whether an authentication is waiting for `release()`.
    var isWaiting: Bool { waiter != nil }

    func authenticate(
        connection: any MACommandSending, serverInfo: ServerInfo
    ) async throws -> AuthOutcome {
        await withCheckedContinuation { waiter = $0 }
        return AuthOutcome(mode: .guest, token: "guest-jwt")
    }

    func release() {
        waiter?.resume()
        waiter = nil
    }
}

/// A flag set from a `@Sendable` closure.
final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var isSet = false

    var value: Bool { lock.withLock { isSet } }

    func set() {
        lock.withLock { isSet = true }
    }
}

@Suite("Managed session (reconnect + snapshot ordering)")
struct SessionTests {
    private let origin = URL(string: "http://192.168.1.10:8095")!

    @Test("events during the snapshot are dropped; later events are delivered")
    func snapshotBeforeEvents() async throws {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        let transport = MockTransport(connections: [connection])
        let session = MASession(
            origin: origin,
            transport: transport,
            authenticator: FakeAuthenticator(),
            backoffDelay: { _ in 0 },
            snapshotHook: { _, _ in
                // This event races the snapshot: it must be dropped.
                connection.push(
                    WireFixtures.eventJSON(event: "queue_time_updated", objectId: "ap1", data: "1.0")
                )
                // Yield so the client pump definitely processed it inside the hook window.
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        )
        let statuses = await session.statuses()
        let events = await session.events()
        await session.start()

        var statusIterator = statuses.makeAsyncIterator()
        var connected = false
        while let status = await statusIterator.next() {
            if case .connected = status {
                connected = true
                break
            }
        }
        #expect(connected)
        // Delivered only after the snapshot completed.
        connection.push(
            WireFixtures.eventJSON(event: "queue_time_updated", objectId: "ap1", data: "2.0")
        )
        var eventIterator = events.makeAsyncIterator()
        let event = await eventIterator.next()
        #expect(event?.data?.numberValue == 2.0)
        await session.stop()
    }

    @Test("a connection estimates the server clock with the time command")
    func estimatesServerClock() async throws {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text), command.command == "time" else { return }
            let serverTime = Date().timeIntervalSince1970 + 30
            connection.push(
                MockReplies.success(messageId: command.messageId, resultJSON: "\(serverTime)")
            )
        }
        let session = MASession(
            origin: origin,
            transport: MockTransport(connections: [connection]),
            authenticator: FakeAuthenticator(),
            backoffDelay: { _ in 0 }
        )
        await session.start()
        for _ in 0..<200 where abs(session.clock.offset - 30) > 0.5 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(abs(session.clock.offset - 30) < 0.5)
        await session.stop()
    }

    @Test("a dropped socket reconnects with a fresh connection")
    func reconnectAfterDrop() async throws {
        let first = MockConnection(greeting: WireFixtures.serverInfoJSON)
        let second = MockConnection(greeting: WireFixtures.serverInfoJSON)
        let transport = MockTransport(connections: [first, second])
        let session = MASession(
            origin: origin,
            transport: transport,
            authenticator: FakeAuthenticator(),
            sleeper: { _ in },
            backoffDelay: { _ in 0 }
        )
        let statuses = await session.statuses()
        await session.start()

        var iterator = statuses.makeAsyncIterator()
        var sawFirstConnect = false
        var sawReconnecting = false
        var sawSecondConnect = false
        while let status = await iterator.next() {
            switch status {
            case .connected:
                if !sawFirstConnect {
                    sawFirstConnect = true
                    first.drop()
                } else {
                    sawSecondConnect = true
                }
            case .reconnecting:
                sawReconnecting = true
            default:
                break
            }
            if sawSecondConnect { break }
        }
        #expect(sawFirstConnect)
        #expect(sawReconnecting)
        #expect(sawSecondConnect)
        #expect(transport.openCount == 2)
        await session.stop()
    }

    @Test("a failed connect retries with backoff until a connection succeeds")
    func transientConnectFailureRetries() async throws {
        let broken = MockConnection(greeting: nil)
        broken.drop()
        let healthy = MockConnection(greeting: WireFixtures.serverInfoJSON)
        let transport = MockTransport(connections: [broken, healthy])
        let session = MASession(
            origin: origin,
            transport: transport,
            authenticator: FakeAuthenticator(),
            sleeper: { _ in },
            backoffDelay: { _ in 0 }
        )
        let statuses = await session.statuses()
        await session.start()
        var iterator = statuses.makeAsyncIterator()
        var connected = false
        while let status = await iterator.next() {
            if case .connected = status {
                connected = true
                break
            }
        }
        #expect(connected)
        #expect(transport.openCount == 2)
        await session.stop()
    }

    @Test("a stop during authentication closes the connection without running the snapshot hook")
    func stopDuringAuthentication() async throws {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        let authenticator = GatedAuthenticator()
        let hookRan = LockedFlag()
        let session = MASession(
            origin: origin,
            transport: MockTransport(connections: [connection]),
            authenticator: authenticator,
            backoffDelay: { _ in 0 },
            snapshotHook: { _, _ in hookRan.set() }
        )
        await session.start()
        for _ in 0..<300 where await !authenticator.isWaiting {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await authenticator.isWaiting)

        await session.stop()
        await authenticator.release()
        for _ in 0..<300 where !connection.isClosed {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(connection.isClosed)
        #expect(!hookRan.value)
    }

    @Test("permanent auth failure stops the session without retrying")
    func permanentAuthFailureStops() async throws {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        let transport = MockTransport(connections: [connection])
        let session = MASession(
            origin: origin,
            transport: transport,
            authenticator: FakeAuthenticator(
                error: MAAuthPermanentError(reason: "viewer code exchange failed")
            ),
            sleeper: { _ in },
            backoffDelay: { _ in 0 }
        )
        let statuses = await session.statuses()
        await session.start()
        var iterator = statuses.makeAsyncIterator()
        var stopReason: MASessionStopReason?
        while let status = await iterator.next() {
            if case .stopped(let reason) = status {
                stopReason = reason
                break
            }
        }
        #expect(stopReason == .authFailed("viewer code exchange failed"))
        #expect(transport.openCount == 1)
    }
}
