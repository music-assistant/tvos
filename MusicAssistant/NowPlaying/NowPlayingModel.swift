import Foundation

/// What the Now Playing screen should render.
public struct NowPlayingPresentation: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Active media with metadata.
        case playing
        /// Connected but nothing is playing on the target player.
        case nothingPlaying
    }

    public var kind: Kind
    public var title: String
    public var artistLine: String?
    public var albumLine: String?
    public var playbackState: PlaybackState
    public var duration: Double?
    public var nextTitle: String?
    public var playerName: String?
}

/// State source for the Now Playing dashboard: applies an authoritative
/// snapshot, then reduces player/queue events filtered to the target player,
/// deriving smooth progress locally from the last (elapsed, capturedAt) anchor.
@MainActor
@Observable
public final class NowPlayingModel {
    public let playerId: String

    public private(set) var player: Player?
    public private(set) var queue: PlayerQueue?
    public private(set) var anchor: ProgressAnchor?
    public private(set) var hasSnapshot = false
    /// Set when the player's active source moved elsewhere and the app layer
    /// should fetch a fresh snapshot.
    public private(set) var needsResync = false

    /// The queue whose events this model applies. `queue_id == player_id` in
    /// MA; when the player reports a different active MA queue, that queue id
    /// is used instead (chosen at snapshot time).
    public private(set) var targetQueueId: String

    public init(playerId: String) {
        self.playerId = playerId
        self.targetQueueId = playerId
    }

    /// Apply an authoritative snapshot (players/all + player_queues/all).
    /// Replaces all prior state; events observed before this are superseded.
    public func applySnapshot(players: [Player], queues: [PlayerQueue], now: Date) {
        let player = players.first(where: { $0.playerId == playerId })
        self.player = player

        var chosenQueue = queues.first(where: { $0.queueId == playerId })
        if let activeSource = player?.activeSource,
            activeSource != playerId,
            let sourceQueue = queues.first(where: { $0.queueId == activeSource })
        {
            chosenQueue = sourceQueue
        }
        self.queue = chosenQueue
        self.targetQueueId = chosenQueue?.queueId ?? playerId
        self.anchor = chosenQueue.map { Self.anchor(fromQueue: $0, now: now) }
        self.hasSnapshot = true
        self.needsResync = false
    }

    /// Reduce a server event into local state. Events arriving before the
    /// first snapshot (or for other players/queues) are ignored.
    public func apply(event: EventMessage, now: Date) {
        guard hasSnapshot else { return }
        switch event.event {
        case .playerUpdated:
            guard event.objectId == playerId else { return }
            guard let updated: Player = event.decodeData() else { return }
            let previousSource = player?.activeSource
            player = updated
            if updated.activeSource != previousSource, updated.activeSource != targetQueueId,
                updated.activeSource != nil || targetQueueId != playerId
            {
                needsResync = true
            }
        case .playerRemoved:
            guard event.objectId == playerId else { return }
            player = nil
            queue = nil
            anchor = nil
        case .queueUpdated, .queueItemsUpdated, .queueAdded:
            guard event.objectId == targetQueueId else { return }
            guard let updated: PlayerQueue = event.decodeData() else { return }
            queue = updated
            anchor = Self.anchor(fromQueue: updated, now: now)
        case .queueTimeUpdated:
            guard event.objectId == targetQueueId else { return }
            guard let elapsed = event.data?.numberValue else { return }
            let playing = queue?.state == .playing
            anchor = ProgressAnchor(
                elapsed: elapsed,
                capturedAt: now,
                speed: queue?.playbackSpeed ?? 1.0,
                isPlaying: playing
            )
        default:
            break
        }
    }

    /// Clear everything (dashboard hidden or replaced).
    public func reset() {
        player = nil
        queue = nil
        anchor = nil
        hasSnapshot = false
        needsResync = false
        targetQueueId = playerId
    }

    public func clearResyncFlag() {
        needsResync = false
    }

    // MARK: - Derived state

    public var currentItem: QueueItem? { queue?.currentItem }
    public var nextItem: QueueItem? { queue?.nextItem }

    public var presentation: NowPlayingPresentation {
        let state = queue?.state ?? player?.playbackState ?? .idle
        let item = currentItem
        let media = player?.currentMedia

        let streamMeta = item?.streamdetails?.streamMetadata
        let title =
            streamMeta?.title
            ?? item?.mediaItem?.name
            ?? item?.name
            ?? media?.title
        let artist = streamMeta?.artist ?? item?.mediaItem?.artistNames ?? media?.artist
        let album = streamMeta?.album ?? item?.mediaItem?.album?.name ?? media?.album

        let hasMedia = item != nil || media?.title != nil
        guard hasMedia, state != .idle, let title, !title.isEmpty else {
            return NowPlayingPresentation(
                kind: .nothingPlaying,
                title: "Nothing playing",
                artistLine: nil,
                albumLine: nil,
                playbackState: .idle,
                duration: nil,
                nextTitle: nil,
                playerName: player?.name
            )
        }
        let duration = item?.duration ?? item?.mediaItem?.duration ?? media?.duration
        let nextTitle = nextItem.flatMap { next -> String? in
            let name = next.mediaItem?.name ?? next.name
            guard let name, !name.isEmpty else { return nil }
            if let artists = next.mediaItem?.artistNames {
                return "\(artists) — \(name)"
            }
            return name
        }
        return NowPlayingPresentation(
            kind: .playing,
            title: title,
            artistLine: artist,
            albumLine: album,
            playbackState: state,
            duration: duration,
            nextTitle: nextTitle,
            playerName: player?.name
        )
    }

    /// Artwork URL for the current item, resolved against the server origin.
    public func artworkURL(origin: URL, size: Int = 1024) -> URL? {
        ImageURLBuilder.artworkURL(
            item: currentItem, playerMedia: player?.currentMedia, origin: origin, size: size
        )
    }

    // MARK: - Private

    private static func anchor(fromQueue queue: PlayerQueue, now: Date) -> ProgressAnchor {
        // Anchored at local receipt time: the server's elapsed_time is current
        // when the object is serialized, and local anchoring avoids clock-skew
        // between server and Apple TV.
        ProgressAnchor(
            elapsed: queue.elapsedTime,
            capturedAt: now,
            speed: queue.playbackSpeed,
            isPlaying: queue.state == .playing
        )
    }
}

extension EventMessage {
    /// Decode the event payload into a typed model (tolerant round-trip).
    public func decodeData<T: Decodable>() -> T? {
        guard let data else { return nil }
        guard let encoded = try? JSONEncoder().encode(data) else { return nil }
        return try? JSONDecoder().decode(T.self, from: encoded)
    }
}
