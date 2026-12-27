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
    /// A first-class plugin source (Spotify Connect, AirPlay receiver, …)
    /// enqueued as a single live item that carries its own capability flags.
    case audioSource = "audio_source"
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
    /// Capture-only input that never plays audio.
    case source
    case controller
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

/// The transport capability flags a player source or audio source advertises
/// (music_assistant_models PlayerSource / AudioSource `can_*` fields): whether
/// Music Assistant can pause/resume, seek within, and skip inside the source.
public struct SourceCapabilities: Sendable, Equatable {
    public let canPlayPause: Bool
    public let canSeek: Bool
    public let canNextPrevious: Bool

    public init(
        canPlayPause: Bool = false, canSeek: Bool = false, canNextPrevious: Bool = false
    ) {
        self.canPlayPause = canPlayPause
        self.canSeek = canSeek
        self.canNextPrevious = canNextPrevious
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
    /// AudioSource capability flags (present only when this item is itself a
    /// plugin AudioSource); read them through `sourceCapabilities`.
    public let canPlayPause: Bool?
    public let canSeek: Bool?
    public let canNextPrevious: Bool?

    enum CodingKeys: String, CodingKey {
        case name, version, uri
        case mediaType = "media_type"
        case artists, album, duration, image, metadata
        case canPlayPause = "can_play_pause"
        case canSeek = "can_seek"
        case canNextPrevious = "can_next_previous"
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
        metadata: MediaItemMetadata? = nil,
        canPlayPause: Bool? = nil,
        canSeek: Bool? = nil,
        canNextPrevious: Bool? = nil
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
        self.canPlayPause = canPlayPause
        self.canSeek = canSeek
        self.canNextPrevious = canNextPrevious
    }

    /// Whether this media item is itself a plugin AudioSource, in which case
    /// its own capability flags drive the transport controls.
    public var isAudioSource: Bool { mediaType == .audioSource }

    /// This item's transport capability flags. Only meaningful when it is an
    /// AudioSource; absent flags default to false.
    public var sourceCapabilities: SourceCapabilities {
        SourceCapabilities(
            canPlayPause: canPlayPause ?? false,
            canSeek: canSeek ?? false,
            canNextPrevious: canNextPrevious ?? false
        )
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
    /// Whether the server is busy with a play action on this queue (starting,
    /// stopping, skipping): `state` is then not yet the outcome of that action.
    public let playActionInProgress: Bool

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

    private enum ExtraKeys: String, CodingKey {
        case extraAttributes = "extra_attributes"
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
        nextItem: QueueItem? = nil,
        playActionInProgress: Bool = false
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
        self.playActionInProgress = playActionInProgress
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
        let extras = try? decoder.container(keyedBy: ExtraKeys.self)
            .decodeIfPresent([String: JSONValue].self, forKey: .extraAttributes)
        playActionInProgress = extras?["play_action_in_progress"]?.boolValue == true
    }
}

/// An sRGB colour as the server sends it: `[r, g, b]`, each channel 0...255.
public struct RGBColor: Codable, Sendable, Hashable {
    public let red: Int
    public let green: Int
    public let blue: Int

    public init(red: Int, green: Int, blue: Int) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        let channels = try (0..<3).map { _ in try container.decode(Int.self) }
        guard container.isAtEnd, channels.allSatisfy((0...255).contains) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "expected three channels in 0...255"
            )
        }
        red = channels[0]
        green = channels[1]
        blue = channels[2]
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(contentsOf: [red, green, blue])
    }
}

/// Colours the server derived from the artwork of the media
/// (music_assistant_models MediaItemPalette), reduced to what the app uses.
/// Decoded tolerantly: a missing, null or malformed colour is nil.
public struct MediaItemPalette: Codable, Sendable, Equatable {
    /// A dark colour of the artwork that white text reads well on.
    public let onLight: RGBColor?

    enum CodingKeys: String, CodingKey {
        case onLight = "on_light"
    }

    public init(onLight: RGBColor? = nil) {
        self.onLight = onLight
    }

    public init(from decoder: Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        onLight = try? container?.decodeIfPresent(RGBColor.self, forKey: .onLight)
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
    /// Colours of the artwork at `imageURL`; nil until the server has resolved
    /// them, which it may send in a later update of the player.
    public let palette: MediaItemPalette?
    public let duration: Double?
    public let queueItemId: String?
    /// Playback position in seconds at `elapsedTimeLastUpdated`.
    public let elapsedTime: Double?
    /// Server time (epoch seconds) at which `elapsedTime` was taken.
    public let elapsedTimeLastUpdated: Double?

    enum CodingKeys: String, CodingKey {
        case uri
        case mediaType = "media_type"
        case title, artist, album
        case imageURL = "image_url"
        case palette, duration
        case queueItemId = "queue_item_id"
        case elapsedTime = "elapsed_time"
        case elapsedTimeLastUpdated = "elapsed_time_last_updated"
    }

    public init(
        uri: String? = nil,
        mediaType: MAMediaType? = nil,
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        imageURL: String? = nil,
        palette: MediaItemPalette? = nil,
        duration: Double? = nil,
        queueItemId: String? = nil,
        elapsedTime: Double? = nil,
        elapsedTimeLastUpdated: Double? = nil
    ) {
        self.uri = uri
        self.mediaType = mediaType
        self.title = title
        self.artist = artist
        self.album = album
        self.imageURL = imageURL
        self.palette = palette
        self.duration = duration
        self.queueItemId = queueItemId
        self.elapsedTime = elapsedTime
        self.elapsedTimeLastUpdated = elapsedTimeLastUpdated
    }
}

/// One selectable/native source a player exposes (music_assistant_models
/// PlayerSource). When it is the player's active source, its capability flags
/// are the primary signal for which transport controls the UI surfaces.
/// Decoded tolerantly: only `id` is required, all flags default to false and
/// unknown fields are ignored.
public struct PlayerSource: Codable, Sendable, Equatable {
    public let id: String
    public let name: String?
    /// A passive source can't be selected/activated by the user.
    public let passive: Bool
    public let canPlayPause: Bool
    public let canSeek: Bool
    public let canNextPrevious: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, passive
        case canPlayPause = "can_play_pause"
        case canSeek = "can_seek"
        case canNextPrevious = "can_next_previous"
    }

    public init(
        id: String,
        name: String? = nil,
        passive: Bool = false,
        canPlayPause: Bool = false,
        canSeek: Bool = false,
        canNextPrevious: Bool = false
    ) {
        self.id = id
        self.name = name
        self.passive = passive
        self.canPlayPause = canPlayPause
        self.canSeek = canSeek
        self.canNextPrevious = canNextPrevious
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        passive = try container.decodeIfPresent(Bool.self, forKey: .passive) ?? false
        canPlayPause = try container.decodeIfPresent(Bool.self, forKey: .canPlayPause) ?? false
        canSeek = try container.decodeIfPresent(Bool.self, forKey: .canSeek) ?? false
        canNextPrevious =
            try container.decodeIfPresent(Bool.self, forKey: .canNextPrevious) ?? false
    }

    /// This source's transport capability flags.
    public var capabilities: SourceCapabilities {
        SourceCapabilities(
            canPlayPause: canPlayPause, canSeek: canSeek, canNextPrevious: canNextPrevious
        )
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
    /// Id of the group player that holds this player, if any.
    public let activeGroup: String?
    /// Id of the player this player is synced to, if any.
    public let syncedTo: String?
    /// Ids of the players that play along with this player; may include its own id.
    public let groupMembers: [String]
    public let currentMedia: PlayerMedia?
    /// The player's native/selectable sources; their capability flags gate the
    /// transport controls when one of them is the active source.
    public let sourceList: [PlayerSource]
    /// What identifies the device behind the player, by the server's name for the
    /// kind of identifier (music_assistant_models IdentifierType, e.g. `ip_address`).
    public let deviceIdentifiers: [String: String]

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
        case activeGroup = "active_group"
        case syncedTo = "synced_to"
        case groupMembers = "group_members"
        case currentMedia = "current_media"
        case sourceList = "source_list"
        case deviceInfo = "device_info"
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
        activeGroup: String? = nil,
        syncedTo: String? = nil,
        groupMembers: [String] = [],
        currentMedia: PlayerMedia? = nil,
        sourceList: [PlayerSource] = [],
        deviceIdentifiers: [String: String] = [:]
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
        self.activeGroup = activeGroup
        self.syncedTo = syncedTo
        self.groupMembers = groupMembers
        self.currentMedia = currentMedia
        self.sourceList = sourceList
        self.deviceIdentifiers = deviceIdentifiers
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
        activeGroup = try container.decodeIfPresent(String.self, forKey: .activeGroup)
        syncedTo = try container.decodeIfPresent(String.self, forKey: .syncedTo)
        groupMembers = try container.decodeIfPresent([String].self, forKey: .groupMembers) ?? []
        currentMedia = try container.decodeIfPresent(PlayerMedia.self, forKey: .currentMedia)
        sourceList = try container.decodeIfPresent([PlayerSource].self, forKey: .sourceList) ?? []
        let deviceInfo = try container.decodeIfPresent(JSONValue.self, forKey: .deviceInfo)
        deviceIdentifiers =
            deviceInfo?["identifiers"]?.objectValue?.compactMapValues(\.stringValue) ?? [:]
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
        try container.encodeIfPresent(activeGroup, forKey: .activeGroup)
        try container.encodeIfPresent(syncedTo, forKey: .syncedTo)
        try container.encode(groupMembers, forKey: .groupMembers)
        try container.encodeIfPresent(currentMedia, forKey: .currentMedia)
        try container.encode(sourceList, forKey: .sourceList)
        try container.encode(["identifiers": deviceIdentifiers], forKey: .deviceInfo)
    }

    /// Whether the player advertises the given capability.
    public func supports(_ feature: PlayerFeature) -> Bool {
        supportedFeatures.contains(feature)
    }

    /// Id of the group player or player this player plays along with, mirroring
    /// the frontend `getGroupedWithPlayerId`. Nil when it plays on its own.
    public var groupedWithPlayerId: String? {
        [activeGroup, syncedTo].compactMap { $0 }.first { !$0.isEmpty }
    }

    /// Whether this is the AirPlay player of the device that has the given addresses.
    public func isAirPlayPlayer(at addresses: Set<RoutableIPAddress>) -> Bool {
        guard deviceIdentifiers["airplay_id"] != nil,
            let address = deviceIdentifiers["ip_address"].flatMap(RoutableIPAddress.init)
        else { return false }
        return addresses.contains(address)
    }

    /// The player's active source resolved against `source_list`, mirroring the
    /// frontend `useActiveSource` composable: the entry whose id matches
    /// `active_source`, falling back to the player's own id. Nil when the
    /// player exposes no matching source.
    public var activeSourceEntry: PlayerSource? {
        guard !sourceList.isEmpty else { return nil }
        let activeId = activeSource ?? playerId
        return sourceList.first(where: { $0.id == activeId })
    }

    /// The queue this player plays, mirroring the frontend `resolvePlayerQueue`:
    /// the queue of its active source, or its own queue while it has no source
    /// and the server marks that queue active. Nil on an external source.
    ///
    /// :param queues: The known queues by queue id.
    public func playingQueue(in queues: [String: PlayerQueue]) -> PlayerQueue? {
        if let activeSource, !activeSource.isEmpty {
            return queues[activeSource]
        }
        guard let ownQueue = queues[playerId], ownQueue.active else { return nil }
        return ownQueue
    }
}

/// Authenticated user summary returned by auth commands.
public struct MAUser: Codable, Sendable, Equatable {
    public let userId: String?
    public let username: String?
    public let role: String?
    public let displayName: String?

    /// Whether the user may send player commands (play/pause, skip, seek).
    /// The server's builtin guest role, which cast viewers sign in with, may not.
    public var canControlPlayers: Bool { role != "guest" }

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

/// A loaded provider instance as listed by the `providers` command. Only the
/// fields the app needs; the rest of the payload is ignored.
public struct ProviderInstance: Codable, Sendable, Equatable {
    /// The provider type, such as `party` or `music_quiz`.
    public let domain: String
    public let instanceId: String?

    enum CodingKeys: String, CodingKey {
        case domain
        case instanceId = "instance_id"
    }

    public init(domain: String, instanceId: String? = nil) {
        self.domain = domain
        self.instanceId = instanceId
    }
}

/// One active dashboard session as reported by `dashboard/sessions` /
/// DASHBOARD_SESSIONS_UPDATED (server PR #4887). Decoded tolerantly: only
/// `dashboard_id` is required, everything else may be absent on contract growth.
public struct DashboardSession: Codable, Sendable, Equatable {
    public let dashboardId: String
    /// The dashboard type (the wire model's `dashboard` field).
    public let type: String?
    public let playerId: String?

    enum CodingKeys: String, CodingKey {
        case dashboardId = "dashboard_id"
        case type = "dashboard"
        case playerId = "player_id"
    }

    public init(dashboardId: String, type: String? = nil, playerId: String? = nil) {
        self.dashboardId = dashboardId
        self.type = type
        self.playerId = playerId
    }
}
