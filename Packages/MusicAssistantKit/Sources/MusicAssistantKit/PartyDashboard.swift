import Foundation

/// Public configuration of the Party dashboard, as returned by the guest-safe
/// `party/config` command (server `PartyConfig` dataclass). Decoded tolerantly:
/// every field falls back to a safe default so a partial or forward-extended
/// payload still yields a usable value.
public struct PartyConfig: Codable, Sendable, Equatable {
    /// Optional custom party name shown as the dashboard title.
    public let partyName: String?
    /// Optional custom hint text shown under the join QR code.
    public let qrText: String?
    /// Shared playback mode: `venue` (a real player plays out loud) or `remote`
    /// (silent-disco; every guest device is its own receiver).
    public let mode: String
    /// Whether the display should show a per-track progress bar.
    public let showProgressBar: Bool
    /// Whether karaoke mode (synced lyrics) is enabled for the party.
    public let karaokeMode: Bool
    /// Whether a lyric line finishes lighting up at its timestamp (true) or
    /// starts lighting up then (false).
    public let highlightAhead: Bool
    /// Whether guests may vote to skip the current song.
    public let enableSkipSong: Bool
    /// Number of distinct guest votes that skips the current song.
    public let skipVotesRequired: Int
    /// Whether the display should shift periodically to avoid burn-in.
    public let antiBurnIn: Bool
    /// Badge colour (hex) for guest-requested tracks.
    public let requestBadgeColor: String?
    /// Badge colour (hex) for boosted tracks.
    public let boostBadgeColor: String?

    enum CodingKeys: String, CodingKey {
        case partyName = "party_name"
        case qrText = "qr_text"
        case mode
        case showProgressBar = "show_progress_bar"
        case karaokeMode = "karaoke_mode"
        case highlightAhead = "highlight_ahead"
        case enableSkipSong = "enable_skip_song"
        case skipVotesRequired = "skip_votes_required"
        case antiBurnIn = "anti_burn_in"
        case requestBadgeColor = "request_badge_color"
        case boostBadgeColor = "boost_badge_color"
    }

    public init(
        partyName: String? = nil,
        qrText: String? = nil,
        mode: String = "venue",
        showProgressBar: Bool = false,
        karaokeMode: Bool = false,
        highlightAhead: Bool = true,
        enableSkipSong: Bool = false,
        skipVotesRequired: Int = 1,
        antiBurnIn: Bool = true,
        requestBadgeColor: String? = nil,
        boostBadgeColor: String? = nil
    ) {
        self.partyName = partyName
        self.qrText = qrText
        self.mode = mode
        self.showProgressBar = showProgressBar
        self.karaokeMode = karaokeMode
        self.highlightAhead = highlightAhead
        self.enableSkipSong = enableSkipSong
        self.skipVotesRequired = skipVotesRequired
        self.antiBurnIn = antiBurnIn
        self.requestBadgeColor = requestBadgeColor
        self.boostBadgeColor = boostBadgeColor
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Empty strings from the server mean "unset"; normalize them to nil so
        // the display falls back to its own defaults.
        partyName = Self.nonEmpty(
            try container.decodeIfPresent(String.self, forKey: .partyName)
        )
        qrText = Self.nonEmpty(try container.decodeIfPresent(String.self, forKey: .qrText))
        mode = try container.decodeIfPresent(String.self, forKey: .mode) ?? "venue"
        showProgressBar =
            try container.decodeIfPresent(Bool.self, forKey: .showProgressBar) ?? false
        karaokeMode = try container.decodeIfPresent(Bool.self, forKey: .karaokeMode) ?? false
        highlightAhead =
            try container.decodeIfPresent(Bool.self, forKey: .highlightAhead) ?? true
        enableSkipSong =
            try container.decodeIfPresent(Bool.self, forKey: .enableSkipSong) ?? false
        skipVotesRequired =
            try container.decodeIfPresent(Int.self, forKey: .skipVotesRequired) ?? 1
        antiBurnIn = try container.decodeIfPresent(Bool.self, forKey: .antiBurnIn) ?? true
        requestBadgeColor = Self.nonEmpty(
            try container.decodeIfPresent(String.self, forKey: .requestBadgeColor)
        )
        boostBadgeColor = Self.nonEmpty(
            try container.decodeIfPresent(String.self, forKey: .boostBadgeColor)
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}

/// A party queue item: the queue item plus the party marks the server keeps in
/// its `extra_attributes`. Unknown or malformed marks read as absent.
public struct PartyQueueEntry: Decodable, Sendable, Equatable, Identifiable {
    public let item: QueueItem
    /// Whether a guest requested this song (`party_guest`).
    public let isGuestRequest: Bool
    /// Whether a guest boosted this song to play next (`party_boosted`).
    public let isBoosted: Bool
    /// Guest votes to skip this song so far (`party_skip_votes`).
    public let skipVotes: Int
    /// Lyrics carried in the media item's metadata, if any.
    public let embeddedLyrics: TrackLyrics
    /// The media item as the server sent it, to hand back in a lyrics lookup.
    public let mediaItemJSON: JSONValue?

    public var id: String { item.queueItemId }

    /// Whether the media item is a track, the only kind lyrics exist for.
    public var isTrack: Bool { item.mediaItem?.mediaType == .track }

    /// Whether the lyrics have to be looked up: a track without lyrics of its own.
    public var needsLyricsLookup: Bool { isTrack && embeddedLyrics.isEmpty }

    enum CodingKeys: String, CodingKey {
        case extraAttributes = "extra_attributes"
        case mediaItem = "media_item"
    }

    public init(
        item: QueueItem,
        isGuestRequest: Bool = false,
        isBoosted: Bool = false,
        skipVotes: Int = 0,
        embeddedLyrics: TrackLyrics = TrackLyrics(),
        mediaItemJSON: JSONValue? = nil
    ) {
        self.item = item
        self.isGuestRequest = isGuestRequest
        self.isBoosted = isBoosted
        self.skipVotes = skipVotes
        self.embeddedLyrics = embeddedLyrics
        self.mediaItemJSON = mediaItemJSON
    }

    public init(from decoder: Decoder) throws {
        item = try QueueItem(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let extras = (try? container.decodeIfPresent(
            [String: JSONValue].self, forKey: .extraAttributes
        )) ?? nil
        isGuestRequest = extras?["party_guest"]?.boolValue == true
        isBoosted = extras?["party_boosted"]?.boolValue == true
        let votes = extras?["party_skip_votes"]?.numberValue.flatMap { Int(exactly: $0.rounded()) }
        skipVotes = max(0, votes ?? 0)
        mediaItemJSON = (try? container.decodeIfPresent(JSONValue.self, forKey: .mediaItem)) ?? nil
        let metadata = mediaItemJSON?["metadata"]
        embeddedLyrics = TrackLyrics(
            plain: metadata?["lyrics"]?.stringValue, synced: metadata?["lrc_lyrics"]?.stringValue
        )
    }
}

/// A track's lyrics: plain text and LRC-timed text, each optional.
public struct TrackLyrics: Sendable, Equatable {
    public let plain: String?
    public let synced: String?

    /// Blank strings are stored as nil.
    public init(plain: String? = nil, synced: String? = nil) {
        self.plain = Self.nonBlank(plain)
        self.synced = Self.nonBlank(synced)
    }

    public var isEmpty: Bool { plain == nil && synced == nil }

    private static func nonBlank(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return value
    }
}

/// Guest-safe read commands for the Party dashboard.
///
/// A thin, stateless wrapper over any `MACommandSending` connection, holding the
/// reads the big-screen display needs: the join URL for the QR code, the party
/// configuration, the party player with its queue and the current song's lyrics.
/// Every command is open to the guest role a cast viewer signs in with.
public struct PartyDashboardClient: Sendable {
    private let connection: any MACommandSending

    /// Create a client bound to one authenticated connection.
    ///
    /// :param connection: The authenticated connection commands are sent over.
    public init(connection: any MACommandSending) {
        self.connection = connection
    }

    /// Fetch the party configuration (`party/config`).
    public func config() async throws -> PartyConfig {
        try await connection.request("party/config", as: PartyConfig.self)
    }

    /// Fetch the guest join URL to render as a QR code (`party/url`).
    ///
    /// :returns: The join URL, or nil when guest access is disabled.
    public func joinURL() async throws -> String? {
        try await connection.rawRequest("party/url", args: nil).stringValue
    }

    /// Fetch the id of the player party playback runs on (`party/player`).
    ///
    /// :returns: The party player id, or nil when no player is available.
    public func partyPlayerId() async throws -> String? {
        try await connection.rawRequest("party/player", args: nil).stringValue
    }

    /// Fetch every player and queue the viewer may see (`players/all`,
    /// `player_queues/all`), to snapshot the party player's playback from.
    public func playback() async throws -> (players: [Player], queues: [PlayerQueue]) {
        let players = try await connection.request("players/all", as: [Player].self)
        let queues = try await connection.request("player_queues/all", as: [PlayerQueue].self)
        return (players, queues)
    }

    /// Fetch a slice of a queue's items (`player_queues/items`). An item that
    /// fails to decode is left out rather than failing the slice.
    ///
    /// :param queueId: The queue to read.
    /// :param limit: The maximum number of items to return.
    /// :param offset: The queue index of the first item.
    public func queueItems(queueId: String, limit: Int, offset: Int) async throws
        -> [PartyQueueEntry]
    {
        let result = try await connection.rawRequest(
            "player_queues/items",
            args: ["queue_id": .string(queueId), "limit": .int(limit), "offset": .int(offset)]
        )
        let decoder = JSONDecoder()
        return (result.arrayValue ?? []).compactMap { value in
            guard let data = try? JSONEncoder().encode(value) else { return nil }
            return try? decoder.decode(PartyQueueEntry.self, from: data)
        }
    }

    /// Look up a track's lyrics (`metadata/get_track_lyrics`).
    ///
    /// :param track: The track's media item exactly as the server sent it.
    public func trackLyrics(track: JSONValue) async throws -> TrackLyrics {
        let result = try await connection.rawRequest(
            "metadata/get_track_lyrics", args: ["track": track]
        )
        let pair = result.arrayValue ?? []
        return TrackLyrics(
            plain: pair.first?.stringValue, synced: pair.dropFirst().first?.stringValue
        )
    }
}
