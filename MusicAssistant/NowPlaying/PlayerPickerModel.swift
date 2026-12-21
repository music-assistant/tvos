import Foundation
import MusicAssistantKit

/// One selectable row in the player picker.
public struct PlayerListEntry: Identifiable, Sendable, Equatable {
    public let playerId: String
    public let name: String
    public let playbackState: PlaybackState
    /// "Artist — Title" of what the player is on, if anything.
    public let nowPlayingLine: String?

    public var id: String { playerId }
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

    public init() {}

    /// Replace all known players/queues with an authoritative snapshot.
    public func applySnapshot(players: [Player], queues: [PlayerQueue]) {
        self.players = Dictionary(
            players.map { ($0.playerId, $0) }, uniquingKeysWith: { _, new in new }
        )
        self.queues = Dictionary(
            queues.map { ($0.queueId, $0) }, uniquingKeysWith: { _, new in new }
        )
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

    /// The players offered by the picker: available, not UI-hidden and of an
    /// audio-playing type — with the displayed player always included so the
    /// current selection can never vanish from its own list.
    public func entries(selectedPlayerId: String?) -> [PlayerListEntry] {
        players.values
            .filter { $0.playerId == selectedPlayerId || isDisplayable($0) }
            .map { entry(for: $0) }
            .sorted {
                ($0.name.lowercased(), $0.playerId) < ($1.name.lowercased(), $1.playerId)
            }
    }

    // MARK: - Private

    private func isDisplayable(_ player: Player) -> Bool {
        guard player.available, !player.hideInUI else { return false }
        switch player.type {
        case .player, .stereoPair, .group, .unknown:
            return true
        case .protocolPlayer, .display, .visualizer, .light, .source, .controller:
            return false
        }
    }

    private func entry(for player: Player) -> PlayerListEntry {
        // Follow the player's active MA queue (group leader) like Now Playing does.
        let queue = player.activeSource.flatMap { queues[$0] } ?? queues[player.playerId]
        let item = queue?.currentItem
        let streamMeta = item?.streamdetails?.streamMetadata
        let title = streamMeta?.title ?? item?.mediaItem?.name ?? item?.name
        let artist = streamMeta?.artist ?? item?.mediaItem?.artistNames
        var line: String?
        if let title, !title.isEmpty {
            line = artist.map { "\($0) — \(title)" } ?? title
        }
        return PlayerListEntry(
            playerId: player.playerId,
            name: player.name ?? player.playerId,
            playbackState: queue?.state ?? player.playbackState,
            nowPlayingLine: line
        )
    }
}
