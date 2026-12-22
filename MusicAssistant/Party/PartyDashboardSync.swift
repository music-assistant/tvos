import Foundation
import MusicAssistantKit

/// Fetches what the Party dashboard needs from the server: everything on a
/// fresh connection, and whatever events marked stale afterwards. Every read is
/// one a guest viewer may make; the display never sends party commands.
@MainActor
enum PartyDashboardSync {
    /// Load the whole party state: configuration, join URL, party player, its
    /// playback and the queue slice. Lyrics the screen needs are left as
    /// pending work, since a lookup can take seconds. `serverOffset` gives the
    /// server clock minus the device clock, in seconds, when playback arrives.
    static func refresh(
        _ model: PartyDashboardModel, client: PartyDashboardClient,
        serverOffset: () -> TimeInterval = { 0 }
    ) async {
        model.requestWork(.reload)
        await load(
            model.takePendingWork(), model: model, client: client, serverOffset: serverOffset
        )
        if model.entryNeedingLyrics != nil {
            model.requestWork(.lyrics)
        }
    }

    /// Perform the work events have marked as pending, if any. `serverOffset`
    /// gives the server clock minus the device clock, in seconds, when playback
    /// arrives.
    static func run(
        _ model: PartyDashboardModel, client: PartyDashboardClient,
        serverOffset: () -> TimeInterval = { 0 }
    ) async {
        await load(
            model.takePendingWork(), model: model, client: client, serverOffset: serverOffset
        )
        await loadLyricsIfNeeded(model, client: client)
        await warmNextLyrics(model, client: client)
    }

    // MARK: - Private

    /// Perform `work`, except for the lyrics.
    private static func load(
        _ work: PartySyncWork, model: PartyDashboardModel, client: PartyDashboardClient,
        serverOffset: () -> TimeInterval
    ) async {
        if work.contains(.reload) {
            await loadConfig(model, client: client)
        }
        var needsSnapshot = work.contains(.playback)
        if !work.isDisjoint(with: [.reload, .partyPlayer]) {
            needsSnapshot = await resolvePartyPlayer(model, client: client) || needsSnapshot
            // A fresh connection may have missed events: always snapshot again.
            needsSnapshot = needsSnapshot || work.contains(.reload)
        }
        var needsQueue = work.contains(.queue)
        if needsSnapshot, let playback = model.playback {
            needsQueue =
                await snapshot(
                    playback, owner: model, client: client, serverOffset: serverOffset
                ) || needsQueue
        }
        if needsQueue {
            await loadQueueSlice(model, client: client)
        }
    }

    private static func loadConfig(_ model: PartyDashboardModel, client: PartyDashboardClient)
        async
    {
        do {
            let config = try await client.config()
            let joinURL = try await client.joinURL()
            model.applyConfig(config, joinURL: joinURL)
        } catch {
            Log.dashboard.warning("Party config fetch failed: \(error)")
        }
    }

    /// Bind playback to the party player; true when it changed.
    private static func resolvePartyPlayer(
        _ model: PartyDashboardModel, client: PartyDashboardClient
    ) async -> Bool {
        do {
            let playerId = try await client.partyPlayerId()
            guard let playerId, !playerId.isEmpty else {
                if model.playback != nil { model.unbindPlayback() }
                return false
            }
            guard model.playback?.playerId != playerId else { return false }
            model.bindPlayback(playerId: playerId)
            return true
        } catch {
            Log.dashboard.warning("Party player fetch failed: \(error)")
            return false
        }
    }

    /// Snapshot the party player's playback; true when it was applied.
    private static func snapshot(
        _ playback: NowPlayingModel, owner: PartyDashboardModel, client: PartyDashboardClient,
        serverOffset: () -> TimeInterval
    ) async -> Bool {
        do {
            let snapshot = try await client.playback()
            guard owner.playback === playback else { return false }
            playback.applySnapshot(
                players: snapshot.players, queues: snapshot.queues, now: Date(),
                serverOffset: serverOffset()
            )
            return true
        } catch {
            Log.dashboard.warning("Party playback snapshot failed: \(error)")
            return false
        }
    }

    private static func loadQueueSlice(
        _ model: PartyDashboardModel, client: PartyDashboardClient
    ) async {
        guard let request = model.queueSliceRequest else { return }
        let generation = model.beginQueueFetch()
        do {
            let entries = try await client.queueItems(
                queueId: request.queueId, limit: request.limit, offset: request.offset
            )
            model.applyQueueWindow(
                PartyQueueWindow(queueId: request.queueId, offset: request.offset, entries: entries),
                generation: generation
            )
        } catch {
            Log.dashboard.warning("Party queue fetch failed: \(error)")
        }
    }

    private static func loadLyricsIfNeeded(
        _ model: PartyDashboardModel, client: PartyDashboardClient
    ) async {
        guard let entry = model.entryNeedingLyrics else { return }
        guard entry.needsLyricsLookup, let track = entry.mediaItemJSON else {
            model.applyLyrics(entry.embeddedLyrics, itemId: entry.id)
            return
        }
        model.beginLyricsLoad(itemId: entry.id)
        do {
            let lyrics = try await client.trackLyrics(track: track)
            model.applyLyrics(lyrics, itemId: entry.id)
        } catch {
            Log.dashboard.warning("Party lyrics fetch failed: \(error)")
            model.applyLyrics(TrackLyrics(), itemId: entry.id)
        }
    }

    /// Look up the next song's lyrics once; the server keeps what it finds.
    private static func warmNextLyrics(
        _ model: PartyDashboardModel, client: PartyDashboardClient
    ) async {
        guard let entry = model.takeEntryToWarmLyrics(), let track = entry.mediaItemJSON else {
            return
        }
        _ = try? await client.trackLyrics(track: track)
    }
}
