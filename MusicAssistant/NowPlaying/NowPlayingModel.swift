import Foundation
import MusicAssistantKit

/// What the Now Playing screen should render.
public struct NowPlayingPresentation: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// The current item with its metadata, whether it plays, is paused or stopped.
        case playing
        /// The target player has no item to show.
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
    /// Whether the timeline shows "Live" instead of a position: a radio stream
    /// resumes live, so it has a position only while it plays.
    public var hidesPosition = false
    /// The artwork colour the background gradient is built from; nil shows the
    /// blurred artwork instead.
    public var backdropColor: RGBColor?
    /// Whether the server may still send `backdropColor`: the media has artwork
    /// whose palette it has not resolved yet.
    public var awaitsBackdropColor = false

    /// Whether a progress bar applies; a stream without a known length shows
    /// only how long it has played, or "Live".
    public var hasProgressBar: Bool { (duration ?? 0) > 0 }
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
    /// Terminate playback (live/radio streams that stop rather than pause).
    case stop
    case next
    case previous
    case seek(position: Double)
}

/// Which transport controls are meaningful for the displayed player and queue.
public struct TransportCapabilities: Sendable, Equatable {
    public var canPlayPause: Bool
    /// Whether the center control surfaces a Stop (terminating playback) instead
    /// of Pause while a live/radio stream is playing. Mirrors the frontend
    /// PlayBtn `showStop`: a live source that can't be paused is stopped instead.
    public var showStop: Bool
    public var canPrevious: Bool
    public var canNext: Bool
    public var canSeek: Bool

    public init(
        canPlayPause: Bool,
        showStop: Bool = false,
        canPrevious: Bool,
        canNext: Bool,
        canSeek: Bool
    ) {
        self.canPlayPause = canPlayPause
        self.showStop = showStop
        self.canPrevious = canPrevious
        self.canNext = canNext
        self.canSeek = canSeek
    }

    /// Whether a center play/pause/stop control should be offered at all.
    public var hasPlayPauseControl: Bool { canPlayPause || showStop }

    public var any: Bool { hasPlayPauseControl || canPrevious || canNext || canSeek }

    public static let none = TransportCapabilities(
        canPlayPause: false, canPrevious: false, canNext: false, canSeek: false
    )

    /// How the center control should render and behave for a given state.
    public struct CenterControl: Sendable, Equatable {
        /// The action the button dispatches when pressed.
        public var action: TransportAction
        /// Whether it renders and acts as a Stop rather than play/pause.
        public var isStop: Bool

        public init(action: TransportAction, isStop: Bool) {
            self.action = action
            self.isStop = isStop
        }
    }

    /// Resolve the center control for the given playback state, or nil when no
    /// center control applies. A live stream surfaces Stop while playing — kept
    /// available even when play/pause is not — otherwise the button is a
    /// normal play/pause gated on `canPlayPause`. Mirrors the frontend PlayBtn.
    public func centerControl(playbackState: PlaybackState) -> CenterControl? {
        if showStop, playbackState == .playing {
            return CenterControl(action: .stop, isStop: true)
        }
        guard canPlayPause else { return nil }
        return CenterControl(action: .playPause, isStop: false)
    }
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
    /// Reconciled by a snapshot or by the next queue event that reports no play
    /// action in progress; expires on its own when the command silently failed.
    public private(set) var optimisticState: PlaybackState?
    /// When the override ends.
    private var optimisticExpiresAt: Date?
    /// How long an optimistic override may bridge the command round-trip.
    static let optimisticLifetime: TimeInterval = 4

    public init(playerId: String) {
        self.playerId = playerId
        self.targetQueueId = playerId
    }

    /// Apply an authoritative snapshot (players/all + player_queues/all).
    /// Replaces all prior state; events observed before this are superseded.
    /// `serverOffset` is the server clock minus the device clock, in seconds.
    public func applySnapshot(
        players: [Player], queues: [PlayerQueue], now: Date, serverOffset: TimeInterval = 0
    ) {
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
        clearOptimisticState()
        reanchor(now: now, serverOffset: serverOffset)
        self.hasSnapshot = true
        self.needsResync = false
    }

    /// Reduce a server event into local state. Events arriving before the
    /// first snapshot (or for other players/queues) are ignored.
    /// `serverOffset` is the server clock minus the device clock, in seconds.
    public func apply(event: EventMessage, now: Date, serverOffset: TimeInterval = 0) {
        guard hasSnapshot else { return }
        switch event.event {
        case .playerUpdated:
            guard event.objectId == playerId else { return }
            guard let updated: Player = event.decodeData() else { return }
            let previousSource = player?.activeSource
            let wasOnQueue = activeQueue != nil
            let hadRadioSong = radioSong != nil
            player = updated
            if updated.activeSource != previousSource, updated.activeSource != targetQueueId,
                updated.activeSource != nil || targetQueueId != playerId
            {
                needsResync = true
            }
            // The player's media drives the timeline while no queue plays; a move
            // back to the queue takes the queue's position. A press ends with its player.
            if activeQueue == nil || !wasOnQueue || !updated.available {
                clearOptimisticState()
                reanchor(now: now, serverOffset: serverOffset)
            } else if hadRadioSong || radioSong != nil {
                // A radio stream's songs come and go with the player's media.
                reanchor(now: now, serverOffset: serverOffset)
            }
        case .playerRemoved:
            guard event.objectId == playerId else { return }
            player = nil
            queue = nil
            anchor = nil
            clearOptimisticState()
        case .queueUpdated, .queueItemsUpdated, .queueAdded:
            guard event.objectId == targetQueueId else { return }
            guard let updated: PlayerQueue = event.decodeData() else { return }
            queue = updated
            // While the server works on a play action its state is not the outcome yet.
            if updated.playActionInProgress, let optimisticExpiresAt, now < optimisticExpiresAt {
                self.optimisticExpiresAt = .distantFuture
            } else {
                clearOptimisticState()
            }
            reanchor(now: now, serverOffset: serverOffset)
        case .queueTimeUpdated:
            // While a radio stream reports its song, this is only how long the station has played.
            guard event.objectId == targetQueueId, activeQueue != nil, radioSong == nil else {
                return
            }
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
    /// the frontend's control buttons and their capability priority.
    ///
    /// Priority (NextBtn / PreviousBtn / PlayBtn.vue): an active AudioSource's
    /// own flags win; otherwise the player's active source (resolved from
    /// `source_list`) flags win, where seeking also needs a known media length
    /// and is off for radio; otherwise it falls back to the queue / native
    /// player tier. In that fallback, on an active MA queue next/previous come
    /// from the queue position (a following / earlier item, or repeat-all), so a
    /// single live/radio stream at index 0 hides previous, and seeking needs a
    /// known item duration (live radio has none); for a non-queue source they
    /// fall back to the native `next_previous` / `seek` features while the player
    /// is actually playing something (`current_media`). Play/pause needs something
    /// to play there: items in the queue, or media on the player. The server stops
    /// a player that cannot pause.
    public var controls: TransportCapabilities {
        guard let player, player.available else { return .none }

        let canPlayPause: Bool
        let canPrevious: Bool
        let canNext: Bool
        let canSeek: Bool

        if let sourceCaps = activeSourceCapabilities {
            // Primary signal: the active (audio) source advertises its own flags.
            canPlayPause = sourceCaps.canPlayPause
            canPrevious = sourceCaps.canNextPrevious
            canNext = sourceCaps.canNextPrevious
            canSeek = sourceCaps.canSeek && hasSeekableMedia
        } else if let queue = activeQueue {
            let index = queue.currentIndex ?? 0
            let itemCount = queue.items ?? 0
            canPlayPause = itemCount > 0
            canPrevious = index > 0 || queue.repeatMode == .all
            canNext = index < itemCount - 1 || queue.nextItem != nil || queue.repeatMode == .all
            canSeek = (currentItemDuration ?? 0) > 0
        } else {
            let hasMedia = player.currentMedia != nil
            canPlayPause = hasMedia
            canPrevious = hasMedia && player.supports(.nextPrevious)
            canNext = hasMedia && player.supports(.nextPrevious)
            canSeek = hasMedia && player.supports(.seek)
        }

        return TransportCapabilities(
            canPlayPause: canPlayPause,
            showStop: resolveShowStop(player: player),
            canPrevious: canPrevious,
            canNext: canNext,
            canSeek: canSeek
        )
    }

    /// The active audio source (music_assistant_models AudioSource): the current
    /// queue item's media item when that item is itself a plugin AudioSource,
    /// whose own capability flags drive the transport controls. Nil otherwise.
    /// Mirrors the frontend `useActiveAudioSource` composable.
    public var activeAudioSource: MediaItemRef? {
        guard let media = currentItem?.mediaItem, media.isAudioSource else { return nil }
        return media
    }

    /// The player's active source entry, resolved from its source list (frontend
    /// `useActiveSource`).
    public var activeSourceEntry: PlayerSource? { player?.activeSourceEntry }

    /// Capability flags of the active-source tier — the active AudioSource first,
    /// then the player's active source — or nil when neither is present, which is
    /// where the controls fall back to the queue / native player tier.
    public var activeSourceCapabilities: SourceCapabilities? {
        activeAudioSource?.sourceCapabilities ?? activeSourceEntry?.capabilities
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
            optimisticExpiresAt = optimisticExpiry(from: now)
            if let anchor {
                self.anchor = ProgressAnchor(
                    elapsed: anchor.elapsed(at: now),
                    capturedAt: now,
                    speed: anchor.speed,
                    isPlaying: target == .playing
                )
            }
        case .stop:
            // Stopping terminates playback: reflect idle and freeze the anchor.
            optimisticState = .idle
            optimisticExpiresAt = optimisticExpiry(from: now)
            if let anchor {
                self.anchor = ProgressAnchor(
                    elapsed: anchor.elapsed(at: now),
                    capturedAt: now,
                    speed: anchor.speed,
                    isPlaying: false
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
        return reportedPlaybackState
    }

    /// Absolute seek position for a relative jump, clamped into the current
    /// item; nil when the current item has no usable duration.
    public func seekTarget(delta: Double, now: Date) -> Double? {
        guard let duration = timelineDuration, duration > 0, let anchor else { return nil }
        let current = anchor.displayElapsed(at: now, duration: duration)
        return min(max(0, current + delta), duration)
    }

    // MARK: - Derived state

    public var currentItem: QueueItem? { activeQueue?.currentItem }
    public var nextItem: QueueItem? { activeQueue?.nextItem }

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
        guard hasMedia, let title, !title.isEmpty else {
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
        let hidesPosition =
            media?.mediaType == .radio && !(state == .playing && reportedPlaybackState == .playing)
        return NowPlayingPresentation(
            kind: .playing,
            title: title,
            artistLine: artist,
            albumLine: album,
            playbackState: state,
            duration: hidesPosition ? nil : timelineDuration,
            upNext: upNext,
            playerName: player?.name,
            hidesPosition: hidesPosition,
            backdropColor: media?.palette?.onLight,
            awaitsBackdropColor: media?.imageURL != nil && media?.palette == nil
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

    /// The queue the player plays; nil while another source (a TV input, Spotify
    /// Connect, AirPlay from a phone) plays instead.
    private var activeQueue: PlayerQueue? {
        guard let queue else { return nil }
        return player?.playingQueue(in: [queue.queueId: queue])
    }

    /// The playback state the server reports, without the optimistic override.
    private var reportedPlaybackState: PlaybackState {
        activeQueue?.state ?? player?.playbackState ?? .idle
    }

    /// Duration of the current queue item, if known.
    private var currentItemDuration: Double? {
        currentItem?.duration ?? currentItem?.mediaItem?.duration
    }

    /// Position and length of the song a radio stream plays, when the stream reports
    /// its songs; `updated` is the server time the position was measured at.
    private typealias RadioSong = (elapsed: Double, updated: Double, duration: Double)

    /// The song the radio stream reports, or nil when the player is on no such stream.
    private var radioSong: RadioSong? {
        guard let media = player?.currentMedia, media.mediaType == .radio,
            let duration = media.duration, duration > 0,
            let elapsed = media.elapsedTime, let updated = media.elapsedTimeLastUpdated
        else { return nil }
        return (elapsed, updated, duration)
    }

    /// Length of what plays, from the same source as the progress anchor.
    private var timelineDuration: Double? {
        if let radioSong { return radioSong.duration }
        return activeQueue != nil ? currentItemDuration : player?.currentMedia?.duration
    }

    /// Whether what plays has a position to seek to: the length the timeline
    /// shows, unless that is a radio stream's song.
    private var hasSeekableMedia: Bool {
        player?.currentMedia?.mediaType != .radio && (timelineDuration ?? 0) > 0
    }

    /// Take the progress anchor from the song a radio stream reports, else from
    /// the active queue, else from the position the player reports with its
    /// current media.
    private func reanchor(now: Date, serverOffset: TimeInterval) {
        if let radioSong {
            // Only a playing stream shows a position, so this has to hold while it plays.
            anchor = ProgressAnchor(
                elapsed: radioSong.elapsed,
                capturedAt: Self.measuredAt(
                    radioSong.updated, now: now, serverOffset: serverOffset
                ),
                isPlaying: reportedPlaybackState == .playing
            )
        } else if let activeQueue {
            // A pressed Stop or Pause holds its position while the queue still reports playing.
            let holdsPress =
                activeQueue.state == .playing && effectivePlaybackState(now: now) != .playing
            if !holdsPress || anchor == nil {
                anchor = Self.anchor(fromQueue: activeQueue, now: now, serverOffset: serverOffset)
            }
        } else if let player, let media = player.currentMedia {
            anchor = Self.anchor(
                fromMedia: media, isPlaying: player.playbackState == .playing, now: now,
                serverOffset: serverOffset
            )
        } else {
            anchor = nil
        }
    }

    /// Mirror the frontend PlayBtn `showStop`: while a live stream is playing,
    /// the center control surfaces a Stop instead of Pause. An active AudioSource
    /// or active source that can't pause stops; radio `current_media` always
    /// stops. The order matches the frontend (audio source, then radio, then
    /// the player's active source).
    private func resolveShowStop(player: Player) -> Bool {
        if let audio = activeAudioSource {
            return !audio.sourceCapabilities.canPlayPause
        }
        if player.currentMedia?.mediaType == .radio {
            return true
        }
        if let source = activeSourceEntry {
            return !source.canPlayPause
        }
        return false
    }

    /// An override lasts for the play action the server works on, else for `optimisticLifetime`.
    private func optimisticExpiry(from now: Date) -> Date {
        activeQueue?.playActionInProgress == true
            ? .distantFuture : now.addingTimeInterval(Self.optimisticLifetime)
    }

    private func clearOptimisticState() {
        optimisticState = nil
        optimisticExpiresAt = nil
    }

    private static func anchor(
        fromQueue queue: PlayerQueue, now: Date, serverOffset: TimeInterval
    ) -> ProgressAnchor {
        ProgressAnchor(
            elapsed: queue.elapsedTime,
            capturedAt: measuredAt(
                queue.elapsedTimeLastUpdated, now: now, serverOffset: serverOffset
            ),
            speed: queue.playbackSpeed,
            isPlaying: queue.state == .playing
        )
    }

    private static func anchor(
        fromMedia media: PlayerMedia, isPlaying: Bool, now: Date, serverOffset: TimeInterval
    ) -> ProgressAnchor? {
        // This position only changes on play, pause or seek, so without the
        // time it was measured at it says nothing.
        guard let elapsed = media.elapsedTime, let updated = media.elapsedTimeLastUpdated else {
            return nil
        }
        return ProgressAnchor(
            elapsed: elapsed,
            capturedAt: measuredAt(updated, now: now, serverOffset: serverOffset),
            isPlaying: isPlaying
        )
    }

    /// The moment on the device clock at which the server measured a position;
    /// `now` when it sent no time with it.
    ///
    /// :param serverTime: When the server measured it, in epoch seconds on its clock.
    private static func measuredAt(
        _ serverTime: Double?, now: Date, serverOffset: TimeInterval
    ) -> Date {
        guard let serverTime else { return now }
        // A position can be measured well before it is sent, never after.
        return now.addingTimeInterval(
            -max(0, now.timeIntervalSince1970 + serverOffset - serverTime)
        )
    }
}
