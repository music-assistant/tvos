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
