import Foundation
import Testing

@testable import MusicAssistantKit

@Suite("Websocket client")
struct WebSocketClientTests {
    private let origin = URL(string: "http://192.168.1.10:8095")!

    private func makeClient() -> (MAWebSocketClient, MockConnection) {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        let transport = MockTransport(connections: [connection])
        let client = MAWebSocketClient(transport: transport, greetingTimeout: 5)
        return (client, connection)
    }

    @Test("connect waits for and returns the server greeting")
    func greeting() async throws {
        let (client, _) = makeClient()
        let info = try await client.connect(origin: origin)
        #expect(info.serverId == "3aeb2810c1b34a52")
        #expect(info.schemaVersion == 38)
        await client.close()
    }

    @Test("results correlate by message id even when they arrive out of order")
    func outOfOrderCorrelation() async throws {
        let (client, connection) = makeClient()
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            // Answer the second command first, then the first.
            if command.command == "cmd/b" {
                connection.push(
                    MockReplies.success(messageId: command.messageId, resultJSON: "\"result-b\"")
                )
                connection.push(MockReplies.success(messageId: "1", resultJSON: "\"result-a\""))
            }
        }
        _ = try await client.connect(origin: origin)
        async let first = client.rawRequest("cmd/a", args: nil)
        // Give the first request a head start so ids are deterministic.
        try await Task.sleep(nanoseconds: 50_000_000)
        async let second = client.rawRequest("cmd/b", args: nil)
        let (resultA, resultB) = try await (first, second)
        #expect(resultA.stringValue == "result-a")
        #expect(resultB.stringValue == "result-b")
        await client.close()
    }

    @Test("error results throw MAApiError with the server code")
    func errorResult() async throws {
        let (client, connection) = makeClient()
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            connection.push(
                MockReplies.error(messageId: command.messageId, code: 23, details: "Invalid token")
            )
        }
        _ = try await client.connect(origin: origin)
        do {
            _ = try await client.rawRequest("auth", args: ["token": .string("x")])
            Issue.record("expected throw")
        } catch let error as MAApiError {
            #expect(error.errorCode == 23)
            #expect(error.details == "Invalid token")
        }
        await client.close()
    }

    @Test("events reach subscribers")
    func eventDelivery() async throws {
        let (client, connection) = makeClient()
        _ = try await client.connect(origin: origin)
        let events = await client.events()
        connection.push(
            WireFixtures.eventJSON(event: "queue_time_updated", objectId: "ap1", data: "12.5")
        )
        var iterator = events.makeAsyncIterator()
        let event = await iterator.next()
        #expect(event?.event == .queueTimeUpdated)
        #expect(event?.data?.numberValue == 12.5)
        await client.close()
    }

    @Test("a dropped connection fails pending requests")
    func dropFailsPending() async throws {
        let (client, connection) = makeClient()
        connection.onSend { _, connection in
            connection.drop()
        }
        _ = try await client.connect(origin: origin)
        do {
            _ = try await client.rawRequest("players/all", args: nil)
            Issue.record("expected throw")
        } catch let error as MATransportError {
            #expect(error == .connectionClosed)
        }
    }

    @Test("partial list results are accumulated into one array")
    func partialResults() async throws {
        let (client, connection) = makeClient()
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            connection.push(
                "{\"message_id\":\"\(command.messageId)\",\"result\":[1,2],\"partial\":true}"
            )
            connection.push(
                "{\"message_id\":\"\(command.messageId)\",\"result\":[3,4],\"partial\":true}"
            )
            connection.push(
                "{\"message_id\":\"\(command.messageId)\",\"result\":[5],\"partial\":false}"
            )
        }
        _ = try await client.connect(origin: origin)
        let result = try await client.rawRequest("music/tracks/library_items", args: nil)
        #expect(result.arrayValue?.count == 5)
        #expect(result.arrayValue?.last?.numberValue == 5)
        await client.close()
    }

    @Test("connect fails cleanly when the socket closes before the greeting")
    func closedBeforeGreeting() async {
        let connection = MockConnection(greeting: nil)
        connection.drop()
        let transport = MockTransport(connections: [connection])
        let client = MAWebSocketClient(transport: transport, greetingTimeout: 5)
        do {
            _ = try await client.connect(origin: origin)
            Issue.record("expected throw")
        } catch {
            // connectionClosed (or greeting timeout on slow machines) is fine;
            // the point is a clean throw, not a hang.
        }
    }
}
