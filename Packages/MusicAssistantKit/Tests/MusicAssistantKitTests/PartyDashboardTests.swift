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

    @Test("skip voting and lyric highlighting settings decode")
    func skipAndHighlightDecode() throws {
        let config = try decode(
            WireFixtures.partyConfigJSON(enableSkipSong: true, skipVotesRequired: 3)
        )
        #expect(config.enableSkipSong)
        #expect(config.skipVotesRequired == 3)
        #expect(config.highlightAhead)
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
        #expect(!config.enableSkipSong)
        #expect(config.skipVotesRequired == 1)
        #expect(config.highlightAhead)
    }
}

@Suite("Party queue entry decoding")
struct PartyQueueEntryDecodingTests {
    private func decode(_ json: String) throws -> PartyQueueEntry {
        try JSONDecoder().decode(PartyQueueEntry.self, from: Data(json.utf8))
    }

    @Test("a guest request decodes with its queue item")
    func guestRequest() throws {
        let entry = try decode(WireFixtures.partyQueueItemJSON())
        #expect(entry.id == "qi7")
        #expect(entry.item.mediaItem?.name == "Guest Song")
        #expect(entry.isGuestRequest)
        #expect(!entry.isBoosted)
        #expect(entry.skipVotes == 0)
        #expect(entry.isTrack)
        #expect(entry.mediaItemJSON?["uri"]?.stringValue == "spotify://track/qi7")
    }

    @Test("boost and skip votes decode, the voter list is ignored")
    func boostAndVotes() throws {
        let entry = try decode(
            WireFixtures.partyQueueItemJSON(
                extraAttributes: #"""
                    {"party_guest":true,"party_boosted":true,"party_skip_votes":2,                    "party_skip_voters":"u1,u2"}
                    """#
            )
        )
        #expect(entry.isGuestRequest)
        #expect(entry.isBoosted)
        #expect(entry.skipVotes == 2)
    }

    @Test("missing, unknown or malformed marks read as absent")
    func tolerantMarks() throws {
        let plain = try decode(WireFixtures.queueItemJSON)
        #expect(!plain.isGuestRequest)
        #expect(!plain.isBoosted)
        #expect(plain.skipVotes == 0)

        let odd = try decode(
            WireFixtures.partyQueueItemJSON(
                extraAttributes: #"{"party_guest":"yes","party_skip_votes":"two","other":1}"#
            )
        )
        #expect(!odd.isGuestRequest)
        #expect(odd.skipVotes == 0)

        let huge = try decode(
            WireFixtures.partyQueueItemJSON(extraAttributes: #"{"party_skip_votes":1e100}"#)
        )
        #expect(huge.skipVotes == 0)

        let notAnObject = try decode(WireFixtures.partyQueueItemJSON(extraAttributes: "[]"))
        #expect(!notAnObject.isGuestRequest)

        let missing = try decode(
            WireFixtures.partyQueueItemJSON().replacingOccurrences(
                of: #","extra_attributes":{"party_guest":true}"#, with: ""
            )
        )
        #expect(!missing.isGuestRequest)
    }

    @Test("lyrics in the media item's metadata are picked up, blank ones are not")
    func embeddedLyrics() throws {
        let entry = try decode(
            WireFixtures.partyQueueItemJSON(
                metadata: #"{"lyrics":"Line one\nLine two","lrc_lyrics":"[00:01.00]Line one"}"#
            )
        )
        #expect(entry.embeddedLyrics.plain == "Line one\nLine two")
        #expect(entry.embeddedLyrics.synced == "[00:01.00]Line one")

        let blank = try decode(
            WireFixtures.partyQueueItemJSON(metadata: #"{"lyrics":"  ","lrc_lyrics":null}"#)
        )
        #expect(blank.embeddedLyrics.isEmpty)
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

    @Test("partyPlayerId() requests party/player and returns the player id")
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

    @Test("queueItems() sends the slice arguments and skips an undecodable item")
    func queueItemsCommand() async throws {
        let items = "[\(WireFixtures.partyQueueItemJSON()),{\"bogus\":true}]"
        let (client, connection) = try await connectedClient { command, connection in
            connection.push(MockReplies.success(messageId: command.messageId, resultJSON: items))
        }
        let entries = try await PartyDashboardClient(connection: client).queueItems(
            queueId: "ap1234567890ab", limit: 6, offset: 5
        )
        #expect(entries.map(\.id) == ["qi7"])
        let sent = try #require(connection.sent.last.flatMap(SentCommand.parse))
        #expect(sent.command == "player_queues/items")
        #expect(sent.args?["queue_id"]?.stringValue == "ap1234567890ab")
        #expect(sent.args?["limit"]?.numberValue == 6)
        #expect(sent.args?["offset"]?.numberValue == 5)
    }

    @Test("trackLyrics() hands the track back and reads the (plain, synced) pair")
    func trackLyricsCommand() async throws {
        let (client, connection) = try await connectedClient { command, connection in
            connection.push(
                MockReplies.success(
                    messageId: command.messageId, resultJSON: #"[null,"[00:01.00]Hello"]"#
                )
            )
        }
        let track: JSONValue = ["uri": "spotify://track/qi7", "media_type": "track"]
        let lyrics = try await PartyDashboardClient(connection: client).trackLyrics(track: track)
        #expect(lyrics.plain == nil)
        #expect(lyrics.synced == "[00:01.00]Hello")
        let sent = try #require(connection.sent.last.flatMap(SentCommand.parse))
        #expect(sent.command == "metadata/get_track_lyrics")
        #expect(sent.args?["track"] == track)
    }
}
