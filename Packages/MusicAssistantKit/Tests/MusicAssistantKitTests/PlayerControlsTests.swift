import Foundation
import Testing

@testable import MusicAssistantKit

@Suite("Player transport commands")
struct PlayerControlsTests {
    private func makeControls() async throws -> (PlayerControls, MockConnection) {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            connection.push(MockReplies.success(messageId: command.messageId, resultJSON: "null"))
        }
        let client = MAWebSocketClient(transport: MockTransport(connections: [connection]))
        _ = try await client.connect(origin: URL(string: "http://192.168.1.10:8095")!)
        return (PlayerControls(connection: client), connection)
    }

    private func lastCommand(on connection: MockConnection) -> SentCommand? {
        connection.sent.last.flatMap(SentCommand.parse)
    }

    @Test("play_pause targets the player id")
    func playPause() async throws {
        let (controls, connection) = try await makeControls()
        try await controls.playPause(playerId: "ap1234567890ab")
        let sent = lastCommand(on: connection)
        #expect(sent?.command == "players/cmd/play_pause")
        #expect(sent?.args == ["player_id": .string("ap1234567890ab")])
    }

    @Test("next targets the player id")
    func next() async throws {
        let (controls, connection) = try await makeControls()
        try await controls.next(playerId: "ap1234567890ab")
        let sent = lastCommand(on: connection)
        #expect(sent?.command == "players/cmd/next")
        #expect(sent?.args == ["player_id": .string("ap1234567890ab")])
    }

    @Test("previous targets the player id")
    func previous() async throws {
        let (controls, connection) = try await makeControls()
        try await controls.previous(playerId: "ap1234567890ab")
        let sent = lastCommand(on: connection)
        #expect(sent?.command == "players/cmd/previous")
        #expect(sent?.args == ["player_id": .string("ap1234567890ab")])
    }

    @Test("seek sends the position rounded to whole seconds")
    func seek() async throws {
        let (controls, connection) = try await makeControls()
        try await controls.seek(playerId: "ap1234567890ab", position: 62.7)
        let sent = lastCommand(on: connection)
        #expect(sent?.command == "players/cmd/seek")
        #expect(sent?.args == ["player_id": .string("ap1234567890ab"), "position": .int(63)])
    }

    @Test("a command error propagates to the caller")
    func errorPropagates() async throws {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            connection.push(
                MockReplies.error(messageId: command.messageId, code: 22, details: "no permission")
            )
        }
        let client = MAWebSocketClient(transport: MockTransport(connections: [connection]))
        _ = try await client.connect(origin: URL(string: "http://192.168.1.10:8095")!)
        let controls = PlayerControls(connection: client)
        await #expect(throws: MAApiError(errorCode: 22, details: "no permission")) {
            try await controls.playPause(playerId: "ap1234567890ab")
        }
    }
}

@Suite("Player capability decoding")
struct PlayerCapabilityDecodingTests {
    private func decodePlayer(_ json: String) throws -> Player {
        try JSONDecoder().decode(Player.self, from: Data(json.utf8))
    }

    @Test("supported features decode tolerantly, unknown values collapse to .unknown")
    func featureDecoding() throws {
        let player = try decodePlayer(
            WireFixtures.playerJSON(
                supportedFeatures: ["pause", "seek", "next_previous", "some_future_feature"]
            )
        )
        #expect(player.supports(.pause))
        #expect(player.supports(.seek))
        #expect(player.supports(.nextPrevious))
        #expect(!player.supports(.volumeSet))
        #expect(player.supportedFeatures.contains(.unknown))
    }

    @Test("player type and hide_in_ui decode with tolerant fallbacks")
    func typeDecoding() throws {
        let regular = try decodePlayer(WireFixtures.playerJSON())
        #expect(regular.type == .player)
        #expect(!regular.hideInUI)
        let hidden = try decodePlayer(
            WireFixtures.playerJSON(type: "protocol", hideInUI: true)
        )
        #expect(hidden.type == .protocolPlayer)
        #expect(hidden.hideInUI)
        let future = try decodePlayer(WireFixtures.playerJSON(type: "hologram"))
        #expect(future.type == .unknown)
    }

    @Test("a player payload without capability fields decodes to safe defaults")
    func missingFieldsDefault() throws {
        let player = try decodePlayer(#"{"player_id":"p1","available":true}"#)
        #expect(player.type == .unknown)
        #expect(!player.hideInUI)
        #expect(player.supportedFeatures.isEmpty)
        #expect(!player.supports(.pause))
    }
}
