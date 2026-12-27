import Foundation
import Testing

@testable import MusicAssistantKit

@Suite("Search results decoding")
struct SearchResultsDecodingTests {
    private func decode(_ json: String) throws -> SearchResults {
        try JSONDecoder().decode(SearchResults.self, from: Data(json.utf8))
    }

    @Test("full media items decode with what a result row shows")
    func fullItems() throws {
        let results = try decode(WireFixtures.searchResultsJSON)

        let artist = try #require(results.artists.first)
        #expect(artist.name == "Artist One")
        #expect(artist.mediaType == .artist)
        #expect(artist.uri == "library://artist/9")
        #expect(artist.bestImage?.proxyId == "artist1")

        let album = try #require(results.albums.first)
        #expect(album.name == "Album Name")
        #expect(album.version == "Deluxe Edition")
        #expect(album.artistNames == "Artist One")
        #expect(album.bestImage?.proxyId == "album1")

        let track = try #require(results.tracks.first)
        #expect(track.name == "Song Title")
        #expect(track.version == "Live")
        #expect(track.artistNames == "Artist One, Artist Two")
        #expect(track.bestImage?.proxyId == "album1")

        let station = try #require(results.radio.first)
        #expect(station.name == "Radio One")
        #expect(station.mediaType == .radio)
        #expect(station.bestImage?.proxyId == "radio1")
    }

    @Test("item mappings decode next to full items")
    func itemMappings() throws {
        let results = try decode(WireFixtures.searchResultsJSON)

        #expect(results.tracks.count == 2)
        let track = try #require(results.tracks.last)
        #expect(track.name == "Song Title Too")
        #expect(track.uri == "tidal--inst2://track/tr2")
        #expect(track.artistNames == nil)
        #expect(track.bestImage == nil)

        let playlist = try #require(results.playlists.first)
        #expect(playlist.name == "Road Trip")
        #expect(playlist.mediaType == .playlist)
        #expect(playlist.bestImage?.proxyId == "playlist1")
    }

    @Test("a missing list decodes as empty")
    func missingLists() throws {
        let results = try decode(#"{"radio":[{"name":"Radio One"}]}"#)
        #expect(results.radio.map(\.name) == ["Radio One"])
        #expect(results.artists.isEmpty)
        #expect(results.albums.isEmpty)
        #expect(results.tracks.isEmpty)
        #expect(results.playlists.isEmpty)
        #expect(try decode("{}").radio.isEmpty)
    }

    @Test("an entry that fails to decode is skipped, the rest is kept in order")
    func brokenEntry() throws {
        let results = try decode(
            """
            {"artists":[{"name":"Artist One"}],\
            "tracks":[{"name":"First"},{"name":{"bogus":true}},"bogus",{"name":"Last"}]}
            """
        )
        #expect(results.tracks.map(\.name) == ["First", "Last"])
        #expect(results.artists.map(\.name) == ["Artist One"])
    }

    @Test("lists of other media types are ignored")
    func otherLists() throws {
        let results = try decode(
            """
            {"genres":[{"name":"Jazz"}],"audiobooks":[{"name":"Book"}],\
            "podcasts":[{"name":"Podcast"}],"sound_effects":"bogus",\
            "tracks":[{"name":"Song Title"}]}
            """
        )
        #expect(results.tracks.map(\.name) == ["Song Title"])
        #expect(results.artists.isEmpty)
        #expect(results.albums.isEmpty)
        #expect(results.playlists.isEmpty)
        #expect(results.radio.isEmpty)
    }
}

@Suite("Music search client")
struct MusicSearchClientTests {
    private func makeClient(resultJSON: String) async throws -> (MusicSearchClient, MockConnection) {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            connection.push(
                MockReplies.success(messageId: command.messageId, resultJSON: resultJSON)
            )
        }
        let client = MAWebSocketClient(transport: MockTransport(connections: [connection]))
        _ = try await client.connect(origin: URL(string: "http://192.168.1.10:8095")!)
        return (MusicSearchClient(connection: client), connection)
    }

    @Test("search() sends the query, media types and limit, and decodes the result")
    func search() async throws {
        let (client, connection) = try await makeClient(resultJSON: WireFixtures.searchResultsJSON)
        let results = try await client.search("song title", limit: 10)
        #expect(results.tracks.map(\.name) == ["Song Title", "Song Title Too"])
        let sent = connection.sent.last.flatMap(SentCommand.parse)
        #expect(sent?.command == "music/search")
        #expect(
            sent?.args == [
                "search_query": "song title",
                "media_types": ["artist", "album", "track", "playlist", "radio"],
                "limit": 10,
            ]
        )
    }

    @Test("play() sends only the queue id and the uri")
    func play() async throws {
        let (client, connection) = try await makeClient(resultJSON: "null")
        try await client.play(uri: "library://track/123", queueId: "ap1234567890ab")
        let sent = connection.sent.last.flatMap(SentCommand.parse)
        #expect(sent?.command == "player_queues/play_media")
        #expect(sent?.args == ["queue_id": "ap1234567890ab", "media": "library://track/123"])
    }
}
