import Foundation
import Testing

@testable import MusicAssistantKit

@Suite("Party dashboard config decoding")
struct PartyConfigDecodingTests {
    private func decode(_ json: String) throws -> PartyConfig {
        try JSONDecoder().decode(PartyConfig.self, from: Data(json.utf8))
    }

    @Test("a full party/config payload decodes the display fields")
    func fullDecode() throws {
        let config = try decode(
            WireFixtures.partyConfigJSON(
                partyName: "Rooftop Party", qrText: "Scan to add songs",
                mode: "venue", showProgressBar: true, karaokeMode: true
            )
        )
        #expect(config.partyName == "Rooftop Party")
        #expect(config.qrText == "Scan to add songs")
        #expect(config.mode == "venue")
        #expect(config.showProgressBar)
        #expect(config.karaokeMode)
        #expect(config.antiBurnIn)
        #expect(config.requestBadgeColor == "#2196F3")
    }

    @Test("empty custom strings normalize to nil")
    func emptyStringsBecomeNil() throws {
        let config = try decode(WireFixtures.partyConfigJSON(partyName: "", qrText: ""))
        #expect(config.partyName == nil)
        #expect(config.qrText == nil)
    }

    @Test("a sparse payload falls back to safe defaults")
    func sparseDefaults() throws {
        let config = try decode(#"{"mode":"remote"}"#)
        #expect(config.mode == "remote")
        #expect(config.partyName == nil)
        #expect(!config.showProgressBar)
        #expect(config.antiBurnIn)
    }
}

@Suite("Party dashboard client")
struct PartyDashboardClientTests {
    private let origin = URL(string: "http://192.168.1.10:8095")!

    private func connectedClient(
        _ responder: @escaping @Sendable (SentCommand, MockConnection) -> Void
    ) async throws -> (MAWebSocketClient, MockConnection) {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            responder(command, connection)
        }
        let client = MAWebSocketClient(transport: MockTransport(connections: [connection]))
        _ = try await client.connect(origin: origin)
        return (client, connection)
    }

    @Test("config() requests party/config and decodes the result")
    func configCommand() async throws {
        let (client, connection) = try await connectedClient { command, connection in
            connection.push(
                MockReplies.success(
                    messageId: command.messageId, resultJSON: WireFixtures.partyConfigJSON()
                )
            )
        }
        let config = try await PartyDashboardClient(connection: client).config()
        #expect(config.partyName == "Rooftop Party")
        #expect(connection.sent.last.flatMap(SentCommand.parse)?.command == "party/config")
    }

    @Test("joinURL() requests party/url and returns the string")
    func joinURLCommand() async throws {
        let joinURL = "http://192.168.1.10:8095/?dashboard=CODE&path=%2Fparty"
        let (client, connection) = try await connectedClient { command, connection in
            connection.push(
                MockReplies.success(messageId: command.messageId, resultJSON: "\"\(joinURL)\"")
            )
        }
        let url = try await PartyDashboardClient(connection: client).joinURL()
        #expect(url == joinURL)
        #expect(connection.sent.last.flatMap(SentCommand.parse)?.command == "party/url")
    }

    @Test("joinURL() maps a null result (guest access disabled) to nil")
    func joinURLNull() async throws {
        let (client, _) = try await connectedClient { command, connection in
            connection.push(MockReplies.success(messageId: command.messageId, resultJSON: "null"))
        }
        let url = try await PartyDashboardClient(connection: client).joinURL()
        #expect(url == nil)
    }

    @Test("partyPlayerId() requests party/player and returns the queue id")
    func partyPlayerCommand() async throws {
        let (client, connection) = try await connectedClient { command, connection in
            connection.push(
                MockReplies.success(
                    messageId: command.messageId, resultJSON: "\"ap1234567890ab\""
                )
            )
        }
        let id = try await PartyDashboardClient(connection: client).partyPlayerId()
        #expect(id == "ap1234567890ab")
        #expect(connection.sent.last.flatMap(SentCommand.parse)?.command == "party/player")
    }
}
