import Foundation

/// The result of a music search (music_assistant_models SearchResults), one list
/// per media type. A list the server leaves out is empty, and an entry that fails
/// to decode is left out of its list.
public struct SearchResults: Decodable, Sendable, Equatable {
    public let artists: [MediaItemRef]
    public let albums: [MediaItemRef]
    public let tracks: [MediaItemRef]
    public let playlists: [MediaItemRef]
    /// Radio stations; the server's key is singular.
    public let radio: [MediaItemRef]

    enum CodingKeys: String, CodingKey {
        case artists, albums, tracks, playlists, radio
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        artists = try Self.items(in: container, forKey: .artists)
        albums = try Self.items(in: container, forKey: .albums)
        tracks = try Self.items(in: container, forKey: .tracks)
        playlists = try Self.items(in: container, forKey: .playlists)
        radio = try Self.items(in: container, forKey: .radio)
    }

    /// A list entry that decodes to nil instead of failing the list it is in.
    private struct Entry: Decodable {
        let item: MediaItemRef?

        init(from decoder: Decoder) throws {
            item = try? MediaItemRef(from: decoder)
        }
    }

    private static func items(
        in container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys
    ) throws -> [MediaItemRef] {
        (try container.decodeIfPresent([Entry].self, forKey: key) ?? []).compactMap(\.item)
    }
}

/// Commands to search for music and start a result on a player.
///
/// A thin, stateless wrapper over any `MACommandSending` connection.
public struct MusicSearchClient: Sendable {
    private let connection: any MACommandSending

    /// Create a client bound to one authenticated connection.
    ///
    /// :param connection: The authenticated connection commands are sent over.
    public init(connection: any MACommandSending) {
        self.connection = connection
    }

    /// Search the library and all music providers for artists, albums, tracks,
    /// playlists and radio stations (`music/search`).
    ///
    /// :param query: The text to search for.
    /// :param limit: The maximum number of results per media type.
    public func search(_ query: String, limit: Int) async throws -> SearchResults {
        try await connection.request(
            "music/search",
            args: [
                "search_query": .string(query),
                "media_types": .array(Self.mediaTypes.map { .string($0.rawValue) }),
                "limit": .int(limit),
            ],
            as: SearchResults.self
        )
    }

    /// Start playing a media item on a queue (`player_queues/play_media`). Whether
    /// it replaces the queued items follows the server's setting for its media type.
    ///
    /// :param uri: The uri of the media item.
    /// :param queueId: The queue to play on; a player id is accepted as well.
    public func play(uri: String, queueId: String) async throws {
        _ = try await connection.rawRequest(
            "player_queues/play_media",
            args: ["queue_id": .string(queueId), "media": .string(uri)]
        )
    }

    private static let mediaTypes: [MAMediaType] = [.artist, .album, .track, .playlist, .radio]
}
