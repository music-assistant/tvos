#if DEBUG
import Foundation
import MusicAssistantKit

extension GalleryScene {
    /// Build a party scene: the party plays on "Patio" with a queue in which
    /// guests requested and boosted songs.
    @MainActor
    func partyState(now: Date) throws -> GalleryState {
        typealias F = GalleryFixtures
        let party = PartyDashboardModel(
            burnInEpoch: self == .partySwapped
                ? now.addingTimeInterval(-PartyDashboardModel.burnInSwapInterval - 1) : now
        )
        let karaoke = [
            .partyKaraoke, .partyKaraokeIntro, .partyKaraokeNoLyrics, .partyKaraokePlainLyrics,
            .partyKaraokeNoGuests,
        ].contains(self)
        var config = WireFixtures.partyConfigJSON(
            partyName: "Rooftop Party", karaokeMode: karaoke, enableSkipSong: true,
            skipVotesRequired: 3
        )
        // The server's default badge colours.
        config = config.replacingOccurrences(of: "#2196F3", with: "#2D6A4F")
            .replacingOccurrences(of: "#FF5722", with: "#B55522")
        let joinURL = "http://192.0.2.10:8095/?dashboard=JOIN42&path=%2Fparty"
        let guestsOff = self == .partyNoGuests || self == .partyKaraokeNoGuests
        party.applyConfig(
            try F.decode(PartyConfig.self, from: config), joinURL: guestsOff ? nil : joinURL
        )

        let queue = partyQueue
        let state = self == .partyPaused ? "paused" : (self == .partyEmpty ? "idle" : "playing")
        let currentTrack = queue.first(where: { $0.index == Self.partyCurrentIndex })?.track
        let items = try queue.map { song in
            try F.json(
                F.queueItem(song.track, queueId: "patio", index: song.index, extra: song.extra)
            )
        }
        let current = queue.firstIndex(where: { $0.index == Self.partyCurrentIndex })
            .map { items[$0] }
        let next = queue.firstIndex(where: { $0.index == Self.partyCurrentIndex + 1 })
            .map { items[$0] }
        let snapshot = try F.snapshot(
            players: self == .partyNoAccess
                ? []
                : [F.player(id: "patio", name: "Patio", state: state, media: currentTrack)],
            queues: [
                WireFixtures.playerQueueJSON(
                    queueId: "patio", state: state, elapsed: partyElapsed,
                    elapsedTimeLastUpdated: nil,
                    currentItem: current, nextItem: next, items: queue.isEmpty ? 0 : 14,
                    currentIndex: queue.isEmpty ? 0 : Self.partyCurrentIndex
                )
            ]
        )
        let playback = party.bindPlayback(playerId: "patio")
        playback.applySnapshot(players: snapshot.players, queues: snapshot.queues, now: now)

        let entries = try F.decode([PartyQueueEntry].self, from: "[\(items.joined(separator: ","))]")
        let offset = entries.first?.item.index ?? 0
        party.applyQueueWindow(
            PartyQueueWindow(queueId: "patio", offset: offset, entries: entries),
            generation: party.beginQueueFetch()
        )
        if karaoke, let entry = party.currentEntry {
            let lyrics =
                switch self {
                case .partyKaraokeNoLyrics: TrackLyrics()
                case .partyKaraokeIntro: TrackLyrics(synced: Self.lateStartLyrics)
                case .partyKaraokePlainLyrics: TrackLyrics(plain: Self.plainLyrics)
                default: TrackLyrics(synced: Self.sunsetParadeLyrics)
                }
            party.applyLyrics(lyrics, itemId: entry.id)
        }
        return GalleryState(phase: .showingDashboard(.party), partyDashboard: party)
    }

    private static let partyCurrentIndex = 5

    /// Seconds into the current song.
    private var partyElapsed: Double {
        switch self {
        case .partyKaraokeIntro: 2
        case .partyKaraoke, .partyKaraokeNoGuests: 31.2
        case .partyKaraokePlainLyrics: 100
        default: 61
        }
    }

    /// The party queue slice around the current song, oldest first.
    private var partyQueue: [(track: GalleryFixtures.Track, index: Int, extra: [String: Any])] {
        typealias F = GalleryFixtures
        let guest: [String: Any] = ["party_guest": true]
        let boost: [String: Any] = ["party_guest": true, "party_boosted": true]
        switch self {
        case .partyEmpty:
            return []
        case .partyLongTitles:
            return [
                (F.copperCoast, 3, [:]),
                (F.neonTides, 4, guest),
                (F.longDrive, 5, guest),
                (F.longDrive.renamed("long-drive-2"), 6, boost),
                (F.glassHorizon, 7, [:]),
                (F.velvetStatic, 8, [:]),
            ]
        default:
            return [
                (F.copperCoast, 3, guest),
                (F.neonTides, 4, [:]),
                (
                    F.sunsetParade, 5,
                    ["party_guest": true, "party_skip_votes": 2, "party_skip_voters": "g1,g2"]
                ),
                (F.paperSatellites, 6, boost),
                (F.glassHorizon, 7, guest),
                (F.velvetStatic, 8, [:]),
            ]
        }
    }

    /// LRC lyrics for the karaoke scenes, about 31 seconds into the song.
    private static let sunsetParadeLyrics = """
        [ar:Juno & The Lanterns]
        [ti:Sunset Parade]
        [00:12.40]Streetlights hum a borrowed tune
        [00:16.80]Paper lanterns chase the moon
        [00:21.20]Every rooftop holds its breath
        [00:25.60]Waiting for the sun to set
        [00:30.10]So come on down to the sunset parade
        [00:34.50]Dancing in the colours that the evening made
        [00:39.00]Hold my hand, we're never too late
        [00:43.40]For the sunset parade
        [00:47.90]
        [00:56.20]Golden hour, golden light
        [01:00.60]Turn the music up tonight
        """

    /// Untimed lyrics for the plain lyrics scene.
    private static let plainLyrics = """
        Streetlights hum a borrowed tune
        Paper lanterns chase the moon
        Every rooftop holds its breath
        Waiting for the sun to set

        So come on down to the sunset parade
        Dancing in the colours that the evening made
        Hold my hand, we're never too late
        For the sunset parade

        Golden hour, golden light
        Turn the music up tonight
        Every window, every street
        Moving to the same old beat

        So come on down to the sunset parade
        Dancing in the colours that the evening made
        Hold my hand, we're never too late
        For the sunset parade
        """

    /// LRC lyrics whose singing starts late enough for the song intro to show.
    private static let lateStartLyrics = """
        [00:24.00]Streetlights hum a borrowed tune
        [00:28.40]Paper lanterns chase the moon
        """
}

extension GalleryFixtures.Track {
    /// The same track under another id, so it gets its own queue item and cover.
    func renamed(_ id: String) -> GalleryFixtures.Track {
        GalleryFixtures.Track(
            id: id, title: title, artists: artists, album: album, duration: duration,
            mediaType: mediaType
        )
    }
}
#endif
