import Foundation

/// Playback state of a player or queue; unknown values decode to `.unknown`.
public enum PlaybackState: String, Sendable, Equatable {
    case idle
    case paused
    case playing
    case unknown
}

extension PlaybackState: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = PlaybackState(rawValue: raw) ?? .unknown
    }
}

/// Media type of an item; unknown values decode to `.unknown`.
public enum MAMediaType: String, Sendable, Equatable {
    case artist, album, track, playlist, radio
    case audiobook, podcast
    case podcastEpisode = "podcast_episode"
    case flowStream = "flow_stream"
    case unknown
}

extension MAMediaType: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MAMediaType(rawValue: raw) ?? .unknown
    }
}

/// Image kind on a media item; unknown values decode to `.unknown`.
public enum MAImageType: String, Sendable, Equatable {
    case thumb, landscape, fanart, logo, clearart, banner, cutout, back, discart, other
    case unknown
}

extension MAImageType: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MAImageType(rawValue: raw) ?? .unknown
    }
}

/// Queue repeat mode; unknown values decode to `.unknown`.
public enum MARepeatMode: String, Sendable, Equatable {
    case off, one, all
    case unknown
}

extension MARepeatMode: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MARepeatMode(rawValue: raw) ?? .unknown
    }
}

/// Player type (music_assistant_models PlayerType); unknown values decode to `.unknown`.
public enum MAPlayerType: String, Sendable, Equatable {
    case player
    case stereoPair = "stereo_pair"
    case group
    /// Generic protocol player wrapped by a universal player; hidden from UIs.
    case protocolPlayer = "protocol"
    case display
    case visualizer
    case light
    case unknown
}

extension MAPlayerType: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MAPlayerType(rawValue: raw) ?? .unknown
    }
}

/// Player capability flag (music_assistant_models PlayerFeature); unknown
/// values decode to `.unknown`.
public enum PlayerFeature: String, Sendable, Equatable {
    case power
    case volumeSet = "volume_set"
    case volumeMute = "volume_mute"
    case pause
    case setMembers = "set_members"
    case multiDeviceDSP = "multi_device_dsp"
    case seek
    case nextPrevious = "next_previous"
    case playAnnouncement = "play_announcement"
    case enqueue
    case selectSoundMode = "select_sound_mode"
    case selectSource = "select_source"
    case options
    case gaplessPlayback = "gapless_playback"
    case gaplessDifferentSamplerate = "gapless_different_samplerate"
    case playMedia = "play_media"
    case unknown
}

extension PlayerFeature: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = PlayerFeature(rawValue: raw) ?? .unknown
    }
}

/// Image reference on a media item (music_assistant_models MediaItemImage).
public struct MediaItemImage: Codable, Sendable, Equatable {
    public let type: MAImageType
    public let path: String
    public let provider: String
    public let remotelyAccessible: Bool
    /// Opaque server-side imageproxy id; fetch at `<origin>/imageproxy/<proxyId>?size=`.
    public let proxyId: String?

    enum CodingKeys: String, CodingKey {
        case type, path, provider
        case remotelyAccessible = "remotely_accessible"
        case proxyId = "proxy_id"
    }

    public init(
        type: MAImageType,
        path: String,
        provider: String,
        remotelyAccessible: Bool = false,
        proxyId: String? = nil
    ) {
        self.type = type
        self.path = path
        self.provider = provider
        self.remotelyAccessible = remotelyAccessible
        self.proxyId = proxyId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decodeIfPresent(MAImageType.self, forKey: .type) ?? .unknown
        path = try container.decodeIfPresent(String.self, forKey: .path) ?? ""
        provider = try container.decodeIfPresent(String.self, forKey: .provider) ?? "builtin"
        remotelyAccessible =
            try container.decodeIfPresent(Bool.self, forKey: .remotelyAccessible) ?? false
        proxyId = try container.decodeIfPresent(String.self, forKey: .proxyId)
    }
}

/// Minimal metadata subset the dashboards need (images only).
public struct MediaItemMetadata: Codable, Sendable, Equatable {
    public let images: [MediaItemImage]?

    public init(images: [MediaItemImage]? = nil) {
        self.images = images
    }
}

/// Artist reference inside a track (full artist or ItemMapping shape).
public struct ArtistRef: Codable, Sendable, Equatable {
    public let name: String?

    public init(name: String? = nil) {
        self.name = name
    }
}

/// Album reference inside a track (full album or ItemMapping shape).
public struct AlbumRef: Codable, Sendable, Equatable {
    public let name: String?
    public let image: MediaItemImage?
    public let metadata: MediaItemMetadata?

    public init(
        name: String? = nil, image: MediaItemImage? = nil, metadata: MediaItemMetadata? = nil
    ) {
        self.name = name
        self.image = image
        self.metadata = metadata
    }

    var bestImage: MediaItemImage? {
        if let image, !image.path.isEmpty { return image }
        if let images = metadata?.images, !images.isEmpty {
            if let thumb = images.first(where: { $0.type == .thumb }) { return thumb }
            return images.first
        }
        return nil
    }
}

/// Reduced view of a media item / item mapping inside a queue item.
/// Decodes both full media items and ItemMapping shapes tolerantly.
public struct MediaItemRef: Codable, Sendable, Equatable {
    public let name: String?
    public let version: String?
    public let uri: String?
    public let mediaType: MAMediaType?
    public let artists: [ArtistRef]?
    public let album: AlbumRef?
    public let duration: Double?
    public let image: MediaItemImage?
    public let metadata: MediaItemMetadata?

    enum CodingKeys: String, CodingKey {
        case name, version, uri
        case mediaType = "media_type"
        case artists, album, duration, image, metadata
    }

    public init(
        name: String? = nil,
        version: String? = nil,
        uri: String? = nil,
        mediaType: MAMediaType? = nil,
        artists: [ArtistRef]? = nil,
        album: AlbumRef? = nil,
        duration: Double? = nil,
        image: MediaItemImage? = nil,
        metadata: MediaItemMetadata? = nil
    ) {
        self.name = name
        self.version = version
        self.uri = uri
        self.mediaType = mediaType
        self.artists = artists
        self.album = album
        self.duration = duration
        self.image = image
        self.metadata = metadata
    }

    /// Display name of all artists joined, if any.
    public var artistNames: String? {
        guard let artists, !artists.isEmpty else { return nil }
        let names = artists.compactMap(\.name)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    /// First usable image: own image, then metadata images (thumb preferred), then album's.
    public var bestImage: MediaItemImage? {
        if let image, !image.path.isEmpty { return image }
        if let images = metadata?.images, !images.isEmpty {
            if let thumb = images.first(where: { $0.type == .thumb }) { return thumb }
            return images.first
        }
        if let albumImage = album?.bestImage { return albumImage }
        return nil
    }
}

/// Live stream metadata carried in a queue item's streamdetails (radio now-playing info).
public struct StreamMetadata: Codable, Sendable, Equatable {
    public let title: String?
    public let artist: String?
    public let album: String?
    public let imageURL: String?

    enum CodingKeys: String, CodingKey {
        case title, artist, album
        case imageURL = "image_url"
    }

    public init(
        title: String? = nil, artist: String? = nil,
        album: String? = nil, imageURL: String? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.imageURL = imageURL
    }
}

/// Reduced view of a queue item's stream details (live metadata only).
public struct StreamDetailsRef: Codable, Sendable, Equatable {
    public let streamMetadata: StreamMetadata?

    enum CodingKeys: String, CodingKey {
        case streamMetadata = "stream_metadata"
    }

    public init(streamMetadata: StreamMetadata? = nil) {
        self.streamMetadata = streamMetadata
    }
}

/// One item in a player queue (music_assistant_models QueueItem).
public struct QueueItem: Codable, Sendable, Equatable {
    public let queueId: String
    public let queueItemId: String
    public let name: String?
    public let duration: Double?
    public let mediaItem: MediaItemRef?
    public let image: MediaItemImage?
    public let index: Int?
    public let available: Bool?
    public let streamdetails: StreamDetailsRef?

    enum CodingKeys: String, CodingKey {
        case queueId = "queue_id"
        case queueItemId = "queue_item_id"
        case name, duration
        case mediaItem = "media_item"
        case image, index, available, streamdetails
    }

    public init(
        queueId: String,
        queueItemId: String,
        name: String? = nil,
        duration: Double? = nil,
        mediaItem: MediaItemRef? = nil,
        image: MediaItemImage? = nil,
        index: Int? = nil,
        available: Bool? = nil,
        streamdetails: StreamDetailsRef? = nil
    ) {
        self.queueId = queueId
        self.queueItemId = queueItemId
        self.name = name
        self.duration = duration
        self.mediaItem = mediaItem
        self.image = image
        self.index = index
        self.available = available
        self.streamdetails = streamdetails
    }
}

/// A player queue (music_assistant_models PlayerQueue). `queueId == playerId` in MA.
public struct PlayerQueue: Codable, Sendable, Equatable {
    public let queueId: String
    public let active: Bool
    public let displayName: String?
    public let available: Bool?
    public let items: Int?
    public let shuffleEnabled: Bool?
    public let repeatMode: MARepeatMode?
    public let currentIndex: Int?
    public let elapsedTime: Double
    public let elapsedTimeLastUpdated: Double?
    public let playbackSpeed: Double
    public let state: PlaybackState
    public let currentItem: QueueItem?
    public let nextItem: QueueItem?

    enum CodingKeys: String, CodingKey {
        case queueId = "queue_id"
        case active
        case displayName = "display_name"
        case available, items
        case shuffleEnabled = "shuffle_enabled"
        case repeatMode = "repeat_mode"
        case currentIndex = "current_index"
        case elapsedTime = "elapsed_time"
        case elapsedTimeLastUpdated = "elapsed_time_last_updated"
        case playbackSpeed = "playback_speed"
        case state
        case currentItem = "current_item"
        case nextItem = "next_item"
    }

    public init(
        queueId: String,
        active: Bool,
        displayName: String? = nil,
        available: Bool? = nil,
        items: Int? = nil,
        shuffleEnabled: Bool? = nil,
        repeatMode: MARepeatMode? = nil,
        currentIndex: Int? = nil,
        elapsedTime: Double = 0,
        elapsedTimeLastUpdated: Double? = nil,
        playbackSpeed: Double = 1.0,
        state: PlaybackState = .idle,
        currentItem: QueueItem? = nil,
        nextItem: QueueItem? = nil
    ) {
        self.queueId = queueId
        self.active = active
        self.displayName = displayName
        self.available = available
        self.items = items
        self.shuffleEnabled = shuffleEnabled
        self.repeatMode = repeatMode
        self.currentIndex = currentIndex
        self.elapsedTime = elapsedTime
        self.elapsedTimeLastUpdated = elapsedTimeLastUpdated
        self.playbackSpeed = playbackSpeed
        self.state = state
        self.currentItem = currentItem
        self.nextItem = nextItem
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        queueId = try container.decode(String.self, forKey: .queueId)
        active = try container.decodeIfPresent(Bool.self, forKey: .active) ?? false
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
        available = try container.decodeIfPresent(Bool.self, forKey: .available)
        items = try container.decodeIfPresent(Int.self, forKey: .items)
        shuffleEnabled = try container.decodeIfPresent(Bool.self, forKey: .shuffleEnabled)
        repeatMode = try container.decodeIfPresent(MARepeatMode.self, forKey: .repeatMode)
        currentIndex = try container.decodeIfPresent(Int.self, forKey: .currentIndex)
        elapsedTime = try container.decodeIfPresent(Double.self, forKey: .elapsedTime) ?? 0
        elapsedTimeLastUpdated = try container.decodeIfPresent(
            Double.self, forKey: .elapsedTimeLastUpdated
        )
        playbackSpeed = try container.decodeIfPresent(Double.self, forKey: .playbackSpeed) ?? 1.0
        state = try container.decodeIfPresent(PlaybackState.self, forKey: .state) ?? .idle
        currentItem = try container.decodeIfPresent(QueueItem.self, forKey: .currentItem)
        nextItem = try container.decodeIfPresent(QueueItem.self, forKey: .nextItem)
    }
}

/// Media currently loaded on a player (music_assistant_models PlayerMedia).
public struct PlayerMedia: Codable, Sendable, Equatable {
    public let uri: String?
    public let mediaType: MAMediaType?
    public let title: String?
    public let artist: String?
    public let album: String?
    public let imageURL: String?
    public let duration: Double?
    public let queueItemId: String?

    enum CodingKeys: String, CodingKey {
        case uri
        case mediaType = "media_type"
        case title, artist, album
        case imageURL = "image_url"
        case duration
        case queueItemId = "queue_item_id"
    }

    public init(
        uri: String? = nil,
        mediaType: MAMediaType? = nil,
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        imageURL: String? = nil,
        duration: Double? = nil,
        queueItemId: String? = nil
    ) {
        self.uri = uri
        self.mediaType = mediaType
        self.title = title
        self.artist = artist
        self.album = album
        self.imageURL = imageURL
        self.duration = duration
        self.queueItemId = queueItemId
    }
}

/// A player (music_assistant_models Player), reduced to what the dashboards need.
public struct Player: Codable, Sendable, Equatable {
    public let playerId: String
    public let provider: String?
    public let name: String?
    public let available: Bool
    public let type: MAPlayerType
    public let hideInUI: Bool
    public let supportedFeatures: Set<PlayerFeature>
    public let playbackState: PlaybackState
    public let powered: Bool?
    public let volumeLevel: Int?
    public let activeSource: String?
    public let currentMedia: PlayerMedia?

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case provider, name, available, type
        case hideInUI = "hide_in_ui"
        case supportedFeatures = "supported_features"
        case playbackState = "playback_state"
        // legacy alias for playback_state, always mirrored by the server
        case state
        case powered
        case volumeLevel = "volume_level"
        case activeSource = "active_source"
        case currentMedia = "current_media"
    }

    public init(
        playerId: String,
        provider: String? = nil,
        name: String? = nil,
        available: Bool = true,
        type: MAPlayerType = .unknown,
        hideInUI: Bool = false,
        supportedFeatures: Set<PlayerFeature> = [],
        playbackState: PlaybackState = .idle,
        powered: Bool? = nil,
        volumeLevel: Int? = nil,
        activeSource: String? = nil,
        currentMedia: PlayerMedia? = nil
    ) {
        self.playerId = playerId
        self.provider = provider
        self.name = name
        self.available = available
        self.type = type
        self.hideInUI = hideInUI
        self.supportedFeatures = supportedFeatures
        self.playbackState = playbackState
        self.powered = powered
        self.volumeLevel = volumeLevel
        self.activeSource = activeSource
        self.currentMedia = currentMedia
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        playerId = try container.decode(String.self, forKey: .playerId)
        provider = try container.decodeIfPresent(String.self, forKey: .provider)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        available = try container.decodeIfPresent(Bool.self, forKey: .available) ?? false
        type = try container.decodeIfPresent(MAPlayerType.self, forKey: .type) ?? .unknown
        hideInUI = try container.decodeIfPresent(Bool.self, forKey: .hideInUI) ?? false
        supportedFeatures = Set(
            try container.decodeIfPresent([PlayerFeature].self, forKey: .supportedFeatures) ?? []
        )
        if let modern = try container.decodeIfPresent(PlaybackState.self, forKey: .playbackState) {
            playbackState = modern
        } else {
            playbackState =
                try container.decodeIfPresent(PlaybackState.self, forKey: .state) ?? .idle
        }
        powered = try container.decodeIfPresent(Bool.self, forKey: .powered)
        volumeLevel = try container.decodeIfPresent(Int.self, forKey: .volumeLevel)
        activeSource = try container.decodeIfPresent(String.self, forKey: .activeSource)
        currentMedia = try container.decodeIfPresent(PlayerMedia.self, forKey: .currentMedia)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(playerId, forKey: .playerId)
        try container.encodeIfPresent(provider, forKey: .provider)
        try container.encodeIfPresent(name, forKey: .name)
        try container.encode(available, forKey: .available)
        try container.encode(type, forKey: .type)
        try container.encode(hideInUI, forKey: .hideInUI)
        try container.encode(
            supportedFeatures.sorted { $0.rawValue < $1.rawValue }, forKey: .supportedFeatures
        )
        try container.encode(playbackState, forKey: .playbackState)
        try container.encodeIfPresent(powered, forKey: .powered)
        try container.encodeIfPresent(volumeLevel, forKey: .volumeLevel)
        try container.encodeIfPresent(activeSource, forKey: .activeSource)
        try container.encodeIfPresent(currentMedia, forKey: .currentMedia)
    }

    /// Whether the player advertises the given capability.
    public func supports(_ feature: PlayerFeature) -> Bool {
        supportedFeatures.contains(feature)
    }
}

/// Authenticated user summary returned by auth commands.
public struct MAUser: Codable, Sendable, Equatable {
    public let userId: String?
    public let username: String?
    public let role: String?
    public let displayName: String?

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case username, role
        case displayName = "display_name"
    }

    public init(
        userId: String? = nil, username: String? = nil,
        role: String? = nil, displayName: String? = nil
    ) {
        self.userId = userId
        self.username = username
        self.role = role
        self.displayName = displayName
    }
}

/// One active dashboard session as reported by `dashboard/sessions` /
/// DASHBOARD_SESSIONS_UPDATED (server PR #4887). Decoded tolerantly: only
/// `dashboard_id` is required, everything else may be absent on contract growth.
public struct DashboardSession: Codable, Sendable, Equatable {
    public let dashboardId: String
    public let type: String?
    public let playerId: String?

    enum CodingKeys: String, CodingKey {
        case dashboardId = "dashboard_id"
        case type
        case playerId = "player_id"
    }

    public init(dashboardId: String, type: String? = nil, playerId: String? = nil) {
        self.dashboardId = dashboardId
        self.type = type
        self.playerId = playerId
    }
}
