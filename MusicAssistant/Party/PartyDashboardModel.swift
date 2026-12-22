import Foundation
import MusicAssistantKit

/// State source for the Party dashboard display.
///
/// Holds the guest-safe party configuration and the guest join URL (rendered as
/// a QR code), plus a `NowPlayingModel` bound to the party queue so current
/// playback is rendered with exactly the same snapshot/event/anchor machinery as
/// the Now Playing dashboard. Around that it keeps a slice of the party queue
/// (with the guests' requests, boosts and skip votes) and, in karaoke mode, the
/// current song's lyrics. Events only mark what needs fetching (`pendingWork`);
/// `PartyDashboardSync` does the fetching.
@MainActor
@Observable
public final class PartyDashboardModel {
    /// What the main area of the screen shows.
    public enum Content: Sendable, Equatable {
        /// The queue stack around the current song.
        case queue
        /// Nothing queued and nothing playing.
        case empty
        /// The party player exists but this display may not see it.
        case playerUnavailable
    }

    /// Lyrics of the current song in karaoke mode, keyed by queue item.
    public enum LyricsState: Sendable, Equatable {
        case none
        case loading(itemId: String)
        /// Nil lyrics: the song has no lyrics.
        case loaded(itemId: String, Lyrics?)
    }

    /// A song's lyrics as the screen shows them.
    public enum Lyrics: Sendable, Equatable {
        /// Timed lines, lit as the song plays.
        case synced(KaraokeLyrics)
        /// Untimed lines.
        case plain([String])

        /// The lyrics in `text`, timed when it has timed lines; nil when it has none.
        public init?(_ text: TrackLyrics) {
            if let synced = KaraokeLyrics(text) {
                self = .synced(synced)
                return
            }
            let lines = (text.plain ?? "").split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard !lines.isEmpty else { return nil }
            self = .plain(lines)
        }
    }

    /// How long the screen keeps one side-by-side order before swapping, so a
    /// static QR code does not burn into the panel.
    public static let burnInSwapInterval: TimeInterval = 10 * 60
    /// Queue items fetched around the current song: two before it, three after.
    static let queueSliceBefore = 2
    static let queueSliceLimit = 6

    public private(set) var config: PartyConfig?
    public private(set) var joinURL: String?
    /// Playback of the party queue; nil until the party player is resolved.
    public private(set) var playback: NowPlayingModel?
    public private(set) var hasConfig = false
    /// Slice of the party queue around the current song.
    public private(set) var queueWindow: PartyQueueWindow?
    public private(set) var lyrics: LyricsState = .none
    /// Start of the burn-in swap cycle.
    public let burnInEpoch: Date
    /// Fetches that events asked for; drained by `PartyDashboardSync`.
    public private(set) var pendingWork: PartySyncWork = []

    @ObservationIgnored private var queueFetchGeneration = 0
    @ObservationIgnored private var warmedLyricsItemIds: Set<String> = []

    public init(burnInEpoch: Date = Date()) {
        self.burnInEpoch = burnInEpoch
    }

    // MARK: - Configuration

    /// QR payload: the guest join URL. Nil hides the QR (guest access disabled).
    public var qrContent: String? { joinURL }

    /// Dashboard title: the configured party name, or a default.
    public var title: String {
        if let name = config?.partyName, !name.isEmpty { return name }
        return String(localized: "Party")
    }

    /// Hint shown under the QR code.
    public var joinHint: String {
        if let text = config?.qrText, !text.isEmpty { return text }
        return String(localized: "Scan to join the party")
    }

    /// Whether to show the per-track progress bar (party configuration).
    public var showsProgressBar: Bool { config?.showProgressBar ?? true }

    /// Whether the screen shows the current song's lyrics (party configuration).
    public var isKaraoke: Bool { config?.karaokeMode ?? false }

    /// Badge colour (hex) for guest-requested songs.
    public var requestBadgeHex: String { config?.requestBadgeColor ?? "#2196F3" }

    /// Badge colour (hex) for boosted songs.
    public var boostBadgeHex: String { config?.boostBadgeColor ?? "#FF5722" }

    /// Votes needed to skip a song, when the screen should count them; nil when
    /// voting is off or one vote skips at once.
    public var skipVotesRequired: Int? {
        guard let config, config.enableSkipSong, config.skipVotesRequired > 1 else { return nil }
        return config.skipVotesRequired
    }

    /// Whether the join panel and the queue swap sides at `date`.
    public func isSwapped(at date: Date) -> Bool {
        guard config?.antiBurnIn ?? true, qrContent != nil else { return false }
        let periods = Int(max(0, date.timeIntervalSince(burnInEpoch)) / Self.burnInSwapInterval)
        return periods % 2 == 1
    }

    /// Apply the party configuration and join URL fetched on show/reconnect.
    public func applyConfig(_ config: PartyConfig, joinURL: String?) {
        self.config = config
        self.joinURL = joinURL
        self.hasConfig = true
    }

    // MARK: - Playback and queue

    /// Bind playback to the resolved party queue, returning the model to
    /// snapshot. A fresh model detaches any previous one, so its identity gates
    /// stale snapshots and events still in flight for the old queue.
    @discardableResult
    public func bindPlayback(playerId: String) -> NowPlayingModel {
        let model = NowPlayingModel(playerId: playerId)
        playback = model
        queueWindow = nil
        lyrics = .none
        return model
    }

    /// Detach playback when the server reports no party player.
    public func unbindPlayback() {
        playback = nil
        queueWindow = nil
        lyrics = .none
    }

    /// What the main area shows.
    public var content: Content {
        if let playback, playback.hasSnapshot, playback.player == nil {
            return .playerUnavailable
        }
        return stack.isEmpty ? .empty : .queue
    }

    /// The songs on screen around the current one, oldest first: two before
    /// and two after it, or the current and next song in karaoke mode.
    public var stack: [PartyStackItem] {
        guard let queue = playback?.queue else { return [] }
        let current = queue.currentItem
        let range = isKaraoke ? 0...1 : -2...2
        if let queueWindow, queueWindow.queueId == queue.queueId,
            let position = queueWindow.position(of: current)
        {
            return range.compactMap { delta -> PartyStackItem? in
                let index = position + delta
                guard queueWindow.entries.indices.contains(index) else { return nil }
                var entry = queueWindow.entries[index]
                // The queue's own current item carries the live stream title.
                if delta == 0, let current, current.queueItemId == entry.id {
                    entry = entry.replacingItem(current)
                }
                return PartyStackItem(entry: entry, role: PartyStackItem.Role(delta: delta))
            }
        }
        // Before the slice arrives: what the queue snapshot itself knows.
        guard let current else { return [] }
        var items = [PartyStackItem(entry: PartyQueueEntry(item: current), role: .current)]
        if let next = queue.nextItem {
            items.append(PartyStackItem(entry: PartyQueueEntry(item: next), role: .next(1)))
        }
        return items
    }

    /// The current song's entry, if any.
    public var currentEntry: PartyQueueEntry? {
        stack.first(where: { $0.role == .current })?.entry
    }

    /// The queue slice to fetch for the current song, or nil when there is no
    /// party queue yet.
    public var queueSliceRequest: (queueId: String, offset: Int, limit: Int)? {
        guard let queue = playback?.queue else { return nil }
        let offset = max(0, (queue.currentIndex ?? 0) - Self.queueSliceBefore)
        return (queue.queueId, offset, Self.queueSliceLimit)
    }

    /// Start fetching a queue slice; pass the returned generation to
    /// `applyQueueWindow` so an older, slower answer cannot win.
    public func beginQueueFetch() -> Int {
        queueFetchGeneration += 1
        return queueFetchGeneration
    }

    /// Apply a fetched slice of the party queue.
    ///
    /// :param window: The slice, or nil to clear it.
    /// :param generation: The value `beginQueueFetch` returned for this fetch.
    public func applyQueueWindow(_ window: PartyQueueWindow?, generation: Int) {
        guard generation == queueFetchGeneration else { return }
        queueWindow = window
    }

    // MARK: - Lyrics

    /// The lyrics state of the current song; `.none` while the state belongs to
    /// another song.
    public var currentLyrics: LyricsState {
        switch lyrics {
        case .loading(let itemId), .loaded(let itemId, _):
            return itemId == currentEntry?.id ? lyrics : .none
        case .none:
            return .none
        }
    }

    /// The current song when its lyrics are wanted, can be had and are neither
    /// loaded nor loading.
    public var entryNeedingLyrics: PartyQueueEntry? {
        guard isKaraoke, let entry = currentEntry, currentLyrics == .none else { return nil }
        // Only the queue slice carries the track to look lyrics up for.
        if entry.needsLyricsLookup, entry.mediaItemJSON == nil { return nil }
        return entry
    }

    /// The next song, once per song, when its lyrics should be looked up ahead
    /// so the server has them ready when it starts: a track without lyrics of
    /// its own, once the current song's lyrics are settled.
    public func takeEntryToWarmLyrics() -> PartyQueueEntry? {
        guard isKaraoke, case .loaded = currentLyrics,
            let next = stack.first(where: { $0.role == .next(1) })?.entry,
            next.needsLyricsLookup, next.mediaItemJSON != nil,
            warmedLyricsItemIds.insert(next.id).inserted
        else { return nil }
        return next
    }

    /// Mark the lyrics of `itemId` as being fetched.
    public func beginLyricsLoad(itemId: String) {
        lyrics = .loading(itemId: itemId)
    }

    /// Apply the lyrics found for a song; ignored when another song is current.
    public func applyLyrics(_ text: TrackLyrics, itemId: String) {
        guard currentEntry?.id == itemId else { return }
        lyrics = .loaded(itemId: itemId, Lyrics(text))
    }

    // MARK: - Events

    /// Route a server event: playback events go to the playback model, and
    /// what the event made stale is added to `pendingWork`.
    /// `serverOffset` is the server clock minus the device clock, in seconds.
    public func apply(event: EventMessage, now: Date = Date(), serverOffset: TimeInterval = 0) {
        playback?.apply(event: event, now: now, serverOffset: serverOffset)
        switch event.event {
        case .providersUpdated, .coreStateUpdated:
            // Party settings were saved, or the join address may have changed.
            pendingWork.insert(.reload)
        case .queueItemsUpdated where event.objectId == playback?.targetQueueId:
            pendingWork.insert(.queue)
        case .queueUpdated:
            noteQueueUpdate(event)
        default:
            break
        }
        if let playback, playback.needsResync {
            playback.clearResyncFlag()
            pendingWork.insert(.playback)
        }
        if entryNeedingLyrics != nil {
            pendingWork.insert(.lyrics)
        }
    }

    /// Ask for work outside of an event (a fresh connection asks for `.reload`).
    public func requestWork(_ work: PartySyncWork) {
        pendingWork.formUnion(work)
    }

    /// Take the pending work, leaving none.
    public func takePendingWork() -> PartySyncWork {
        defer { pendingWork = [] }
        return pendingWork
    }

    // MARK: - Private

    private func noteQueueUpdate(_ event: EventMessage) {
        guard let queueId = event.objectId else { return }
        if queueId == playback?.targetQueueId {
            if queueWindowIsStale { pendingWork.insert(.queue) }
        } else if let queue: PlayerQueue = event.decodeData(), queue.state == .playing {
            // The party may follow whichever queue plays.
            pendingWork.insert(.partyPlayer)
        }
    }

    /// Whether the slice is not the one around the current song.
    private var queueWindowIsStale: Bool {
        guard let queue = playback?.queue else { return false }
        guard let queueWindow, queueWindow.queueId == queue.queueId else { return true }
        guard let current = queue.currentItem else { return !queueWindow.entries.isEmpty }
        guard queueWindow.offset == queueSliceRequest?.offset else { return true }
        let expected = (queue.currentIndex ?? 0) - queueWindow.offset
        return !queueWindow.entries.indices.contains(expected)
            || queueWindow.entries[expected].id != current.queueItemId
    }
}

/// Fetches an event can ask for.
public struct PartySyncWork: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Configuration, join URL, party player and everything below.
    public static let reload = PartySyncWork(rawValue: 1 << 0)
    /// Which player the party plays on.
    public static let partyPlayer = PartySyncWork(rawValue: 1 << 1)
    /// A fresh playback snapshot of the party player.
    public static let playback = PartySyncWork(rawValue: 1 << 2)
    /// The queue slice around the current song.
    public static let queue = PartySyncWork(rawValue: 1 << 3)
    /// The current song's lyrics.
    public static let lyrics = PartySyncWork(rawValue: 1 << 4)
}

/// A slice of the party queue.
public struct PartyQueueWindow: Sendable, Equatable {
    public let queueId: String
    /// Queue index of the first entry.
    public let offset: Int
    public let entries: [PartyQueueEntry]

    public init(queueId: String, offset: Int, entries: [PartyQueueEntry]) {
        self.queueId = queueId
        self.offset = offset
        self.entries = entries
    }

    /// Position of the current song in `entries`, nil when the slice lacks it.
    func position(of current: QueueItem?) -> Int? {
        guard let current else { return nil }
        return entries.firstIndex(where: { $0.id == current.queueItemId })
    }
}

/// One song on the Party screen and where it sits relative to the current one.
public struct PartyStackItem: Sendable, Equatable, Identifiable {
    public enum Role: Sendable, Equatable {
        /// Already played, `n` songs back.
        case previous(Int)
        case current
        /// Coming up, `n` songs ahead.
        case next(Int)

        init(delta: Int) {
            if delta < 0 {
                self = .previous(-delta)
            } else if delta > 0 {
                self = .next(delta)
            } else {
                self = .current
            }
        }
    }

    public let entry: PartyQueueEntry
    public let role: Role
    public var id: String { entry.id }
}

extension PartyQueueEntry {
    /// This entry with its queue item replaced, keeping the party marks.
    func replacingItem(_ item: QueueItem) -> PartyQueueEntry {
        PartyQueueEntry(
            item: item, isGuestRequest: isGuestRequest, isBoosted: isBoosted,
            skipVotes: skipVotes, embeddedLyrics: embeddedLyrics, mediaItemJSON: mediaItemJSON
        )
    }
}
