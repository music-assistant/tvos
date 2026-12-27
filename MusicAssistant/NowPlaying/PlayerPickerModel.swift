import Foundation
import MusicAssistantKit

/// One player in a player list (the Now Playing picker, the home screen cards).
public struct PlayerListEntry: Identifiable, Sendable, Equatable {
    public let playerId: String
    public let name: String
    public let playbackState: PlaybackState
    /// Title of what the player is on, if anything.
    public let title: String?
    public let artist: String?
    /// The current queue item, for the artwork.
    let currentItem: QueueItem?
    /// What the player reports it plays, for the artwork of an external source.
    let currentMedia: PlayerMedia?
    /// How many other available players are synced to this player; 0 for a group player.
    var syncedPlayerCount = 0
    /// Whether the player is the Apple TV the app runs on.
    var isThisDevice = false

    public var id: String { playerId }

    /// Whether the player is on something: playing or paused, with a title.
    public var isActive: Bool { playbackState != .idle && title != nil }

    /// "Artist — Title" of what the player is on, if anything.
    public var nowPlayingLine: String? {
        guard let title else { return nil }
        return artist.map { "\($0) — \(title)" } ?? title
    }

    /// "+N" for the players synced to this one, shown after its name. Nil without any.
    var syncedPlayersSuffix: String? {
        syncedPlayerCount > 0 ? "+\(syncedPlayerCount)" : nil
    }

    /// "This device" for the player that is the Apple TV the app runs on, shown next to
    /// its name. Nil for any other player.
    var thisDeviceLabel: String? {
        guard isThisDevice else { return nil }
        return String(
            localized: "This device",
            comment: "Label on one player in the list of players: the player that is the Apple TV the app runs on."
        )
    }

    /// What VoiceOver calls the player: its name, the "+N" of its synced players and
    /// whether it is this device.
    var accessibilityName: String {
        let fullName = [name, syncedPlayersSuffix].compactMap { $0 }.joined(separator: " ")
        return [fullName, thisDeviceLabel].compactMap { $0 }.joined(separator: ", ")
    }

    /// What VoiceOver says after the player's name: its state and what it is on.
    var accessibilityStatus: String {
        let state: String? =
            switch playbackState {
            case .playing: String(localized: "Playing")
            case .paused: String(localized: "Paused")
            case .idle, .unknown: nil
            }
        let parts = playbackState == .idle ? [] : [state, title, artist].compactMap { $0 }
        return parts.isEmpty ? String(localized: "Not playing") : parts.joined(separator: ", ")
    }

    /// Artwork of what the player is on, resolved against the server origin.
    public func artworkURL(origin: URL, size: Int) -> URL? {
        ImageURLBuilder.artworkURL(
            item: currentItem, playerMedia: currentMedia, origin: origin, size: size
        )
    }
}

/// State source for the player picker: keeps the players/queues known from the
/// snapshot plus player/queue events, and derives the filtered, sorted list of
/// players that make sense to display on a TV dashboard. A player-filtered
/// (guest) session simply yields the few players the server returned.
@MainActor
@Observable
public final class PlayerPickerModel {
    public private(set) var players: [String: Player] = [:]
    public private(set) var queues: [String: PlayerQueue] = [:]
    public private(set) var hasSnapshot = false
    private var deviceAddresses: Set<RoutableIPAddress> = []

    public init() {}

    /// The player that is the Apple TV the app runs on: the one available AirPlay
    /// player with an address of this device. Nil without one, or with several.
    public var thisDevicePlayerId: String? {
        let matches = players.values.filter {
            $0.available && $0.isAirPlayPlayer(at: deviceAddresses)
        }
        return matches.count == 1 ? matches.first?.playerId : nil
    }

    /// Replace all known players/queues with an authoritative snapshot.
    /// `deviceAddresses` are the addresses of the Apple TV the app runs on.
    public func applySnapshot(
        players: [Player], queues: [PlayerQueue], deviceAddresses: Set<RoutableIPAddress> = []
    ) {
        self.players = Dictionary(
            players.map { ($0.playerId, $0) }, uniquingKeysWith: { _, new in new }
        )
        self.queues = Dictionary(
            queues.map { ($0.queueId, $0) }, uniquingKeysWith: { _, new in new }
        )
        self.deviceAddresses = deviceAddresses
        hasSnapshot = true
    }

    /// Reduce a player/queue event into the picker state.
    public func apply(event: EventMessage) {
        switch event.event {
        case .playerAdded, .playerUpdated:
            guard let player: Player = event.decodeData() else { return }
            players[player.playerId] = player
        case .playerRemoved:
            guard let id = event.objectId else { return }
            players.removeValue(forKey: id)
            queues.removeValue(forKey: id)
        case .queueAdded, .queueUpdated, .queueItemsUpdated:
            guard let queue: PlayerQueue = event.decodeData() else { return }
            queues[queue.queueId] = queue
        default:
            break
        }
    }

    /// The players offered by the picker: available, not UI-hidden, of an
    /// audio-playing type and not playing along with a group or another player —
    /// with the displayed player always included so the current selection can
    /// never vanish from its own list. This device comes first, the others follow
    /// by name.
    public func entries(selectedPlayerId: String?) -> [PlayerListEntry] {
        let thisDevicePlayerId = thisDevicePlayerId
        return players.values
            .filter { $0.playerId == selectedPlayerId || isDisplayable($0) }
            .map { entry(for: $0, isThisDevice: $0.playerId == thisDevicePlayerId) }
            .sorted {
                if $0.isThisDevice != $1.isThisDevice { return $0.isThisDevice }
                return ($0.name.lowercased(), $0.playerId) < ($1.name.lowercased(), $1.playerId)
            }
    }

    // MARK: - Private

    private func isDisplayable(_ player: Player) -> Bool {
        guard player.available, !player.hideInUI, player.groupedWithPlayerId == nil else {
            return false
        }
        switch player.type {
        case .player, .stereoPair, .group, .unknown:
            return true
        case .protocolPlayer, .display, .visualizer, .light, .source, .controller:
            return false
        }
    }

    private func entry(for player: Player, isThisDevice: Bool) -> PlayerListEntry {
        // On an external source the player plays no queue and reports its media itself.
        let queue = player.playingQueue(in: queues)
        let item = queue?.currentItem
        let media = player.currentMedia
        let streamMeta = item?.streamdetails?.streamMetadata
        let title = streamMeta?.title ?? item?.mediaItem?.name ?? item?.name ?? media?.title
        let artist = streamMeta?.artist ?? item?.mediaItem?.artistNames ?? media?.artist
        let hasTitle = title.map { !$0.isEmpty } ?? false
        return PlayerListEntry(
            playerId: player.playerId,
            name: player.name ?? player.playerId,
            playbackState: queue?.state ?? player.playbackState,
            title: hasTitle ? title : nil,
            artist: hasTitle ? artist : nil,
            currentItem: item,
            currentMedia: media,
            syncedPlayerCount: syncedPlayerCount(of: player),
            isThisDevice: isThisDevice
        )
    }

    /// The number of other available players synced to the player, mirroring the
    /// frontend `getSyncedPlayerCount`.
    private func syncedPlayerCount(of player: Player) -> Int {
        guard player.type != .group else { return 0 }
        return player.groupMembers.count {
            $0 != player.playerId && players[$0]?.available == true
        }
    }
}
