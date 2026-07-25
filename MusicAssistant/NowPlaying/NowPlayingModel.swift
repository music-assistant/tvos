import Foundation
import MusicAssistantKit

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
    public var upNext: UpNextInfo?
    public var playerName: String?
}

/// The queued next track shown as the unobtrusive "Up Next" element.
public struct UpNextInfo: Sendable, Equatable {
    public var title: String
    public var artistLine: String?
}

/// A user-initiated transport action: applied to local state optimistically,
/// then sent to the server, which reconciles through its regular events.
public enum TransportAction: Sendable, Equatable {
    case playPause
    case next
    case previous
    case seek(position: Double)
}

/// Which transport controls are meaningful for the displayed player and queue.
public struct TransportCapabilities: Sendable, Equatable {
    public var canPlayPause: Bool
    public var canPrevious: Bool
    public var canNext: Bool
    public var canSeek: Bool

    public var any: Bool { canPlayPause || canPrevious || canNext || canSeek }

    public static let none = TransportCapabilities(
        canPlayPause: false, canPrevious: false, canNext: false, canSeek: false
    )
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

    /// Local playback-state override from a transport action still in flight.
    /// Reconciled by the next authoritative queue event or snapshot; expires
    /// on its own when the command silently failed.
    public private(set) var optimisticState: PlaybackState?
    private var optimisticExpiresAt: Date?
    /// How long an optimistic override may bridge the command round-trip.
    static let optimisticLifetime: TimeInterval = 4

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
        clearOptimisticState()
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
            clearOptimisticState()
        case .queueTimeUpdated:
            guard event.objectId == targetQueueId else { return }
            guard let elapsed = event.data?.numberValue else { return }
            let playing = effectivePlaybackState(now: now) == .playing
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
        clearOptimisticState()
    }

    public func clearResyncFlag() {
        needsResync = false
    }

    // MARK: - Transport

    /// Which transport controls the displayed player/queue supports, mirroring
    /// the frontend's control buttons. On an active MA queue, next/previous come
    /// from the queue position (a following / earlier item, or repeat-all), so a
    /// single live/radio stream at index 0 hides previous; seeking needs a known
    /// item duration (live radio has none). For a non-queue source they fall back
    /// to the native `next_previous` / `seek` features, but only while the player
    /// is actually playing something (`current_media`). Play/pause needs the
    /// player's `pause` feature.
    /// (A source that advertises its own `can_next_previous`/`can_seek` — e.g.
    /// Spotify Connect — isn't modelled yet and would override this.)
    public var controls: TransportCapabilities {
        guard let player, player.available else { return .none }
        let queueActive = queue?.active == true
        let canPlayPause = player.supports(.pause)
        let canPrevious: Bool
        let canNext: Bool
        let canSeek: Bool
        if queueActive {
            let index = queue?.currentIndex ?? 0
            let itemCount = queue?.items ?? 0
            canPrevious = index > 0 || queue?.repeatMode == .all
            canNext = index < itemCount - 1 || queue?.nextItem != nil || queue?.repeatMode == .all
            canSeek = (currentItemDuration ?? 0) > 0
        } else {
            let hasMedia = player.currentMedia != nil
            canPrevious = hasMedia && player.supports(.nextPrevious)
            canNext = hasMedia && player.supports(.nextPrevious)
            canSeek = hasMedia && player.supports(.seek)
        }
        return TransportCapabilities(
            canPlayPause: canPlayPause,
            canPrevious: canPrevious,
            canNext: canNext,
            canSeek: canSeek
        )
    }

    /// Apply a transport action to local state ahead of the server round-trip,
    /// so the UI reacts instantly. Authoritative queue events and snapshots
    /// reconcile the result; a stale override expires on its own.
    public func applyOptimistic(_ action: TransportAction, now: Date) {
        let speed = queue?.playbackSpeed ?? 1.0
        switch action {
        case .playPause:
            let target: PlaybackState =
                effectivePlaybackState(now: now) == .playing ? .paused : .playing
            optimisticState = target
            optimisticExpiresAt = now.addingTimeInterval(Self.optimisticLifetime)
            if let anchor {
                self.anchor = ProgressAnchor(
                    elapsed: anchor.elapsed(at: now),
                    capturedAt: now,
                    speed: anchor.speed,
                    isPlaying: target == .playing
                )
            }
        case .next, .previous:
            anchor = ProgressAnchor(
                elapsed: 0, capturedAt: now, speed: speed,
                isPlaying: anchor?.isPlaying ?? false
            )
        case .seek(let position):
            anchor = ProgressAnchor(
                elapsed: position, capturedAt: now, speed: speed,
                isPlaying: anchor?.isPlaying ?? false
            )
        }
    }

    /// Playback state with a non-expired optimistic override applied.
    public func effectivePlaybackState(now: Date) -> PlaybackState {
        if let optimisticState, let optimisticExpiresAt, now < optimisticExpiresAt {
            return optimisticState
        }
        return queue?.state ?? player?.playbackState ?? .idle
    }

    /// Absolute seek position for a relative jump, clamped into the current
    /// item; nil when the current item has no usable duration.
    public func seekTarget(delta: Double, now: Date) -> Double? {
        guard let duration = currentItemDuration, duration > 0, let anchor else { return nil }
        let current = anchor.displayElapsed(at: now, duration: duration)
        return min(max(0, current + delta), duration)
    }

    // MARK: - Derived state

    public var currentItem: QueueItem? { queue?.currentItem }
    public var nextItem: QueueItem? { queue?.nextItem }

    public var presentation: NowPlayingPresentation {
        let state = effectivePlaybackState(now: Date())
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
                upNext: nil,
                playerName: player?.name
            )
        }
        let upNext = nextItem.flatMap { next -> UpNextInfo? in
            let name = next.mediaItem?.name ?? next.name
            guard let name, !name.isEmpty else { return nil }
            return UpNextInfo(title: name, artistLine: next.mediaItem?.artistNames)
        }
        return NowPlayingPresentation(
            kind: .playing,
            title: title,
            artistLine: artist,
            albumLine: album,
            playbackState: state,
            duration: currentItemDuration ?? media?.duration,
            upNext: upNext,
            playerName: player?.name
        )
    }

    /// Artwork URL for the current item, resolved against the server origin.
    public func artworkURL(origin: URL, size: Int = 1024) -> URL? {
        ImageURLBuilder.artworkURL(
            item: currentItem, playerMedia: player?.currentMedia, origin: origin, size: size
        )
    }

    /// Artwork URL for the Up Next thumbnail, resolved against the server origin.
    public func upNextArtworkURL(origin: URL, size: Int = 160) -> URL? {
        ImageURLBuilder.artworkURL(item: nextItem, playerMedia: nil, origin: origin, size: size)
    }

    // MARK: - Private

    /// Duration of the current queue item, if known.
    private var currentItemDuration: Double? {
        currentItem?.duration ?? currentItem?.mediaItem?.duration
    }

    private func clearOptimisticState() {
        optimisticState = nil
        optimisticExpiresAt = nil
    }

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
