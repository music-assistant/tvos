import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@Suite("Progress anchor math")
struct ProgressAnchorTests {
    let start = Date(timeIntervalSince1970: 1_753_221_000)

    @Test("playing progress advances from the anchor")
    func playingAdvances() {
        let anchor = ProgressAnchor(elapsed: 10, capturedAt: start, isPlaying: true)
        #expect(anchor.elapsed(at: start) == 10)
        #expect(anchor.elapsed(at: start.addingTimeInterval(5)) == 15)
        #expect(anchor.elapsed(at: start.addingTimeInterval(61.5)) == 71.5)
    }

    @Test("paused progress is frozen at the anchor")
    func pausedFrozen() {
        let anchor = ProgressAnchor(elapsed: 33, capturedAt: start, isPlaying: false)
        #expect(anchor.elapsed(at: start.addingTimeInterval(120)) == 33)
    }

    @Test("playback speed scales the derived progress")
    func speedScales() {
        let anchor = ProgressAnchor(elapsed: 10, capturedAt: start, speed: 1.5, isPlaying: true)
        #expect(anchor.elapsed(at: start.addingTimeInterval(10)) == 25)
    }

    @Test("a seek is a new anchor, not an accumulation")
    func seekReanchors() {
        var anchor = ProgressAnchor(elapsed: 10, capturedAt: start, isPlaying: true)
        _ = anchor.elapsed(at: start.addingTimeInterval(30))
        // seek to 200 at t+30
        anchor = ProgressAnchor(
            elapsed: 200, capturedAt: start.addingTimeInterval(30), isPlaying: true
        )
        #expect(anchor.elapsed(at: start.addingTimeInterval(31)) == 201)
    }

    @Test("display position clamps into the track duration")
    func clampsToDuration() {
        let anchor = ProgressAnchor(elapsed: 295, capturedAt: start, isPlaying: true)
        #expect(anchor.displayElapsed(at: start.addingTimeInterval(30), duration: 300) == 300)
        #expect(anchor.fraction(at: start.addingTimeInterval(30), duration: 300) == 1)
        #expect(anchor.fraction(at: start, duration: nil) == nil)
    }

    @Test("a clock that jumps backwards never yields negative progress")
    func clockSkewSafe() {
        let anchor = ProgressAnchor(elapsed: 5, capturedAt: start, isPlaying: true)
        #expect(anchor.elapsed(at: start.addingTimeInterval(-100)) == 5)
    }
}

@MainActor
@Suite("Now Playing state reduction")
struct NowPlayingModelTests {
    let now = Date(timeIntervalSince1970: 1_753_221_000)

    private func decodePlayer(_ json: String) -> Player {
        try! JSONDecoder().decode(Player.self, from: json.data(using: .utf8)!)
    }

    private func decodeQueue(_ json: String) -> PlayerQueue {
        try! JSONDecoder().decode(PlayerQueue.self, from: json.data(using: .utf8)!)
    }

    private func makeModel() -> NowPlayingModel {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON())],
            queues: [decodeQueue(WireFixtures.playerQueueJSON())],
            now: now
        )
        return model
    }

    @Test("events before the snapshot are ignored")
    func eventsBeforeSnapshotIgnored() {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        let event = EventMessage(
            event: .queueTimeUpdated, objectId: "ap1234567890ab", data: .double(99)
        )
        model.apply(event: event, now: now)
        #expect(model.anchor == nil)
        #expect(!model.hasSnapshot)
    }

    @Test("the snapshot binds player, queue and anchor")
    func snapshotBinds() {
        let model = makeModel()
        #expect(model.player?.playerId == "ap1234567890ab")
        #expect(model.queue?.queueId == "ap1234567890ab")
        #expect(model.targetQueueId == "ap1234567890ab")
        #expect(model.anchor?.elapsed == 42.5)
        #expect(model.anchor?.capturedAt == now)
        #expect(model.anchor?.isPlaying == true)
        #expect(model.hasSnapshot)
    }

    @Test(
        "a queue's position counts from when the server measured it, on the server's clock",
        arguments: [0.0, 90.0, -90.0]
    )
    func anchorsAtServerMeasurement(serverAhead: Double) {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        // Measured 4 s before `now`, on a server clock `serverAhead` ahead of the device.
        let snapshotQueue = WireFixtures.playerQueueJSON(
            elapsed: 42.5, elapsedTimeLastUpdated: now.timeIntervalSince1970 + serverAhead - 4
        )
        model.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON())],
            queues: [decodeQueue(snapshotQueue)],
            now: now, serverOffset: serverAhead
        )
        #expect(model.anchor?.elapsed(at: now) == 46.5)

        let later = now.addingTimeInterval(20)
        let updatedQueue = WireFixtures.playerQueueJSON(
            elapsed: 100, elapsedTimeLastUpdated: later.timeIntervalSince1970 + serverAhead - 3
        )
        model.apply(
            event: EventMessage(
                event: .queueUpdated, objectId: "ap1234567890ab",
                data: try! JSONDecoder().decode(JSONValue.self, from: Data(updatedQueue.utf8))
            ),
            now: later, serverOffset: serverAhead
        )
        #expect(model.anchor?.elapsed(at: later) == 103)
    }

    @Test("queue_time_updated re-anchors at the event time")
    func timeEventReanchors() {
        let model = makeModel()
        let later = now.addingTimeInterval(10)
        model.apply(
            event: EventMessage(
                event: .queueTimeUpdated, objectId: "ap1234567890ab", data: .double(184.2)
            ),
            now: later
        )
        #expect(model.anchor?.elapsed == 184.2)
        #expect(model.anchor?.capturedAt == later)
        // Derived position continues from the new anchor.
        #expect(model.anchor?.elapsed(at: later.addingTimeInterval(2)) == 186.2)
    }

    @Test("queue_updated replaces the queue and pauses freeze the anchor")
    func queueUpdateAndPause() {
        let model = makeModel()
        let paused = decodeQueue(WireFixtures.playerQueueJSON(state: "paused", elapsed: 60))
        let later = now.addingTimeInterval(5)
        model.apply(
            event: EventMessage(
                event: .queueUpdated, objectId: "ap1234567890ab",
                data: try! JSONDecoder().decode(
                    JSONValue.self,
                    from: WireFixtures.playerQueueJSON(state: "paused", elapsed: 60)
                        .data(using: .utf8)!
                )
            ),
            now: later
        )
        #expect(model.queue?.state == .paused)
        #expect(model.anchor?.isPlaying == false)
        #expect(model.anchor?.elapsed(at: later.addingTimeInterval(30)) == 60)
        _ = paused
    }

    @Test("events for other players and queues are ignored")
    func otherIdsIgnored() {
        let model = makeModel()
        model.apply(
            event: EventMessage(
                event: .queueTimeUpdated, objectId: "other-player", data: .double(1)
            ),
            now: now
        )
        #expect(model.anchor?.elapsed == 42.5)
        model.apply(
            event: EventMessage(event: .playerRemoved, objectId: "other-player"),
            now: now
        )
        #expect(model.player != nil)
    }

    @Test("a fresh snapshot supersedes state from a previous session")
    func snapshotReplacesStaleState() {
        let model = makeModel()
        model.apply(
            event: EventMessage(
                event: .queueTimeUpdated, objectId: "ap1234567890ab", data: .double(200)
            ),
            now: now
        )
        #expect(model.anchor?.elapsed == 200)
        // Reconnect snapshot with the authoritative position wins.
        let later = now.addingTimeInterval(30)
        model.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON())],
            queues: [
                decodeQueue(
                    WireFixtures.playerQueueJSON(
                        elapsed: 120, elapsedTimeLastUpdated: later.timeIntervalSince1970
                    )
                )
            ],
            now: later
        )
        #expect(model.anchor?.elapsed == 120)
        #expect(model.anchor?.capturedAt == later)
    }

    @Test("presentation renders title, artists, album and next-up")
    func presentationFields() {
        let model = makeModel()
        let presentation = model.presentation
        #expect(presentation.kind == .playing)
        // Live stream metadata has priority over static media item fields.
        #expect(presentation.title == "Live Title")
        #expect(presentation.artistLine == "Live Artist")
        #expect(presentation.playbackState == .playing)
        #expect(presentation.duration == 300)
        #expect(presentation.playerName == "Living Room")
    }

    @Test("an empty queue presents as nothing playing")
    func idlePresentsNothingPlaying() {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON(state: "idle", hasCurrentMedia: false))],
            queues: [
                decodeQueue(WireFixtures.playerQueueJSON(state: "idle", currentItem: nil))
            ],
            now: now
        )
        #expect(model.presentation.kind == .nothingPlaying)
    }

    @Test("a missing player presents as nothing playing")
    func missingPlayer() {
        let model = NowPlayingModel(playerId: "ghost")
        model.applySnapshot(players: [], queues: [], now: now)
        #expect(model.presentation.kind == .nothingPlaying)
        #expect(model.anchor == nil)
    }

    @Test("player_removed clears the display")
    func playerRemovedClears() {
        let model = makeModel()
        model.apply(
            event: EventMessage(event: .playerRemoved, objectId: "ap1234567890ab"),
            now: now
        )
        #expect(model.player == nil)
        #expect(model.presentation.kind == .nothingPlaying)
    }

    @Test("an active source change requests a resync")
    func activeSourceChangeRequestsResync() {
        let model = makeModel()
        let moved = WireFixtures.playerJSON(activeSource: "group-queue-1")
        model.apply(
            event: EventMessage(
                event: .playerUpdated, objectId: "ap1234567890ab",
                data: try! JSONDecoder().decode(
                    JSONValue.self, from: moved.data(using: .utf8)!
                )
            ),
            now: now
        )
        #expect(model.needsResync)
    }

    @Test("snapshot follows the player's active MA queue when it differs")
    func activeSourceBinding() {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON(activeSource: "leader-1"))],
            queues: [
                decodeQueue(WireFixtures.playerQueueJSON(queueId: "leader-1", elapsed: 7)),
                decodeQueue(WireFixtures.playerQueueJSON()),
            ],
            now: now
        )
        #expect(model.targetQueueId == "leader-1")
        #expect(model.anchor?.elapsed == 7)
    }

    /// The player on an external source, its own queue inactive and holding an older item.
    private func makeExternalSourceModel() -> NowPlayingModel {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON(activeSource: "spotify_connect"))],
            queues: [decodeQueue(WireFixtures.playerQueueJSON(state: "idle", active: false))],
            now: now
        )
        return model
    }

    @Test("an external source shows what the player reports, not its inactive queue")
    func externalSourcePresentation() {
        let presentation = makeExternalSourceModel().presentation
        #expect(presentation.kind == .playing)
        #expect(presentation.title == "Song Title")
        #expect(presentation.artistLine == "Artist One")
        #expect(presentation.albumLine == "Album Name")
        #expect(presentation.playbackState == .playing)
        #expect(presentation.duration == 300)
        #expect(presentation.upNext == nil)
    }

    @Test("an external source's progress runs from the position the player reports")
    func externalSourceProgress() {
        let model = makeExternalSourceModel()
        // current_media reports 12.5 s at the server time `now`.
        #expect(model.anchor?.elapsed(at: now.addingTimeInterval(10)) == 22.5)
        model.apply(
            event: EventMessage(
                event: .queueTimeUpdated, objectId: "ap1234567890ab", data: .double(99)
            ),
            now: now
        )
        #expect(model.anchor?.elapsed(at: now.addingTimeInterval(10)) == 22.5)
        let paused = WireFixtures.playerJSON(state: "paused", activeSource: "spotify_connect")
        model.apply(
            event: EventMessage(
                event: .playerUpdated, objectId: "ap1234567890ab",
                data: try! JSONDecoder().decode(JSONValue.self, from: Data(paused.utf8))
            ),
            now: now
        )
        #expect(model.anchor?.isPlaying == false)
        #expect(model.presentation.playbackState == .paused)
    }

    @Test(
        "an external source's position counts from when the server measured it, on the server's clock",
        arguments: [0.0, 90.0]
    )
    func externalSourceAnchorsAtServerMeasurement(serverAhead: Double) {
        // current_media reports 12.5 s at the fixture's time, read on the server's clock.
        let player = WireFixtures.playerJSON(activeSource: "spotify_connect")
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(player)],
            queues: [decodeQueue(WireFixtures.playerQueueJSON(state: "idle", active: false))],
            now: now, serverOffset: serverAhead
        )
        #expect(model.anchor?.elapsed(at: now) == 12.5 + serverAhead)

        let later = now.addingTimeInterval(20)
        model.apply(
            event: EventMessage(
                event: .playerUpdated, objectId: "ap1234567890ab",
                data: try! JSONDecoder().decode(JSONValue.self, from: Data(player.utf8))
            ),
            now: later, serverOffset: serverAhead
        )
        #expect(model.anchor?.elapsed(at: later) == 32.5 + serverAhead)
    }

    @Test("a player that moves back to its queue takes the queue's position")
    func backToQueueReanchors() {
        let model = makeExternalSourceModel()
        func event(_ kind: MAEventType, _ json: String) -> EventMessage {
            EventMessage(
                event: kind, objectId: "ap1234567890ab",
                data: try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
            )
        }
        // The queue reports first, while the player still names the other source.
        model.apply(event: event(.queueUpdated, WireFixtures.playerQueueJSON(elapsed: 7)), now: now)
        model.apply(event: event(.playerUpdated, WireFixtures.playerJSON()), now: now)
        #expect(model.presentation.title == "Live Title")
        #expect(model.anchor?.elapsed(at: now) == 7)
    }

    @Test("a player that moves to an external source shows what it reports right away")
    func externalSourceAfterPlayerUpdate() {
        let model = makeModel()
        #expect(model.presentation.title == "Live Title")
        let moved = WireFixtures.playerJSON(activeSource: "spotify_connect")
        model.apply(
            event: EventMessage(
                event: .playerUpdated, objectId: "ap1234567890ab",
                data: try! JSONDecoder().decode(JSONValue.self, from: Data(moved.utf8))
            ),
            now: now
        )
        #expect(model.presentation.title == "Song Title")
        #expect(model.anchor?.elapsed(at: now) == 12.5)
    }

    /// A player on a radio stream that reports `song` (its length, and its position at a
    /// server time), or reports no song when nil.
    private func radioPlayerJSON(song: (duration: Double, elapsed: Double, at: Double)?) -> String {
        let json = WireFixtures.playerJSON(currentMediaType: "radio")
        var player = try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
        var media = player["current_media"] as! [String: Any]
        media["duration"] = song?.duration ?? NSNull()
        if let song {
            media["elapsed_time"] = song.elapsed
            media["elapsed_time_last_updated"] = song.at
        }
        player["current_media"] = media
        return String(decoding: try! JSONSerialization.data(withJSONObject: player), as: UTF8.self)
    }

    /// A queue that has played a radio station for 1312 s, measured at server time `now`.
    private func radioQueueJSON(state: String = "playing") -> String {
        WireFixtures.playerQueueJSON(
            state: state, elapsed: 1_312, elapsedTimeLastUpdated: now.timeIntervalSince1970,
            currentItem: TransportCapabilityTests.radioItemJSON, items: 1, currentIndex: 0
        )
    }

    private func event(_ kind: MAEventType, _ json: String) -> EventMessage {
        EventMessage(
            event: kind, objectId: "ap1234567890ab",
            data: try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        )
    }

    @Test(
        "a radio stream that reports its song shows where in that song it is",
        arguments: [0.0, 90.0]
    )
    func radioSongTiming(serverAhead: Double) {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        // The song is 12.5 s in, measured 4 s before `now` on a server clock `serverAhead` ahead.
        let song = (duration: 300.0, elapsed: 12.5, at: now.timeIntervalSince1970 + serverAhead - 4)
        model.applySnapshot(
            players: [decodePlayer(radioPlayerJSON(song: song))],
            queues: [decodeQueue(radioQueueJSON())],
            now: now, serverOffset: serverAhead
        )
        #expect(model.presentation.duration == 300)
        #expect(model.presentation.hasProgressBar)
        #expect(model.anchor?.elapsed(at: now) == 16.5)
        // The station time does not move the song's position.
        model.apply(
            event: EventMessage(
                event: .queueTimeUpdated, objectId: "ap1234567890ab", data: .double(1_400)
            ),
            now: now, serverOffset: serverAhead
        )
        #expect(model.anchor?.elapsed(at: now) == 16.5)
        #expect(!model.controls.canSeek)
        #expect(model.controls.showStop)
    }

    @Test("a radio stream's next song re-anchors, and without a song the station time returns")
    func radioSongChanges() {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(radioPlayerJSON(song: (300, 12.5, now.timeIntervalSince1970)))],
            queues: [decodeQueue(radioQueueJSON())],
            now: now
        )
        let later = now.addingTimeInterval(30)
        let nextSong = (duration: 200.0, elapsed: 0.0, at: later.timeIntervalSince1970)
        model.apply(event: event(.playerUpdated, radioPlayerJSON(song: nextSong)), now: later)
        #expect(model.presentation.duration == 200)
        #expect(model.anchor?.elapsed(at: later.addingTimeInterval(10)) == 10)

        model.apply(event: event(.playerUpdated, radioPlayerJSON(song: nil)), now: later)
        #expect(model.presentation.duration == nil)
        #expect(!model.presentation.hasProgressBar)
        #expect(model.anchor?.elapsed(at: later) == 1_342)
        model.apply(
            event: EventMessage(
                event: .queueTimeUpdated, objectId: "ap1234567890ab", data: .double(1_400)
            ),
            now: later
        )
        #expect(model.anchor?.elapsed(at: later) == 1_400)
    }

    @Test("a paused radio stream shows no position, also when it reports its song")
    func radioSongPaused() {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(radioPlayerJSON(song: (300, 12.5, now.timeIntervalSince1970)))],
            queues: [decodeQueue(radioQueueJSON())],
            now: now
        )
        #expect(model.presentation.hasProgressBar)
        model.apply(
            event: event(.queueUpdated, radioQueueJSON(state: "paused")),
            now: now.addingTimeInterval(50)
        )
        #expect(model.presentation.playbackState == .paused)
        #expect(model.presentation.hidesPosition)
        #expect(!model.presentation.hasProgressBar)
    }

    @Test("the palette of the player's media colours the background")
    func backdropFromPalette() {
        let presentation = makeModel().presentation
        #expect(presentation.backdropColor == RGBColor(red: 60, green: 43, blue: 94))
        #expect(!presentation.awaitsBackdropColor)
    }

    @Test("a palette the server sends after its media colours the background then")
    func backdropArrivesLater() {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON(palette: "null"))],
            queues: [decodeQueue(WireFixtures.playerQueueJSON())],
            now: now
        )
        #expect(model.presentation.backdropColor == nil)
        #expect(model.presentation.awaitsBackdropColor)
        model.apply(event: event(.playerUpdated, WireFixtures.playerJSON()), now: now)
        #expect(model.presentation.backdropColor == RGBColor(red: 60, green: 43, blue: 94))
        #expect(!model.presentation.awaitsBackdropColor)
    }

    @Test(
        "no palette is awaited once resolved, without artwork or with nothing playing",
        arguments: [
            WireFixtures.playerJSON(palette: #"{"on_light":null}"#),
            WireFixtures.playerJSON(palette: "null").replacingOccurrences(
                of: #""image_url":"/imageproxy/cc33dd44?size=512""#, with: #""image_url":null"#
            ),
            WireFixtures.playerJSON(state: "idle", hasCurrentMedia: false),
        ]
    )
    func noBackdropAwaited(playerJSON: String) {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(playerJSON)],
            queues: [decodeQueue(WireFixtures.playerQueueJSON())],
            now: now
        )
        #expect(model.presentation.backdropColor == nil)
        #expect(!model.presentation.awaitsBackdropColor)
    }
}

@Suite("Palette gradient")
struct PaletteGradientTests {
    // Expected colours: `Color(base).lighten(0.25)` / `.darken(0.25)` of the
    // `color` package (5.0.3) the web's Now Playing dashboard uses.
    @Test(
        "lightens the top and darkens the bottom by a quarter, as the web does",
        arguments: [
            ([60, 43, 94], [75, 54, 118], [45, 32, 70]),
            ([63, 127, 114], [79, 159, 143], [47, 95, 86]),
            ([92, 35, 85], [115, 44, 106], [69, 26, 64]),
            ([200, 30, 30], [226, 62, 62], [150, 23, 23]),
            // Rounds the way the web does only with the hue normalised as the package does.
            ([56, 32, 192], [82, 58, 222], [42, 24, 144]),
            ([128, 128, 128], [160, 160, 160], [96, 96, 96]),
            ([0, 0, 0], [0, 0, 0], [0, 0, 0]),
            ([255, 255, 255], [255, 255, 255], [191, 191, 191]),
        ] as [([Int], [Int], [Int])]
    )
    func matchesWeb(base: [Int], top: [Int], bottom: [Int]) {
        func color(_ channels: [Int]) -> RGBColor {
            RGBColor(red: channels[0], green: channels[1], blue: channels[2])
        }
        let gradient = PaletteGradient(base: color(base))
        #expect(gradient.top == color(top))
        #expect(gradient.bottom == color(bottom))
    }
}

@Suite("Artwork URL resolution")
struct ImageURLBuilderTests {
    let origin = URL(string: "http://192.168.1.10:8095")!

    @Test("proxy ids build the opaque imageproxy URL with a normalized size")
    func proxyIdForm() {
        let image = MediaItemImage(
            type: .thumb, path: "https://cdn.example.com/a.jpg", provider: "spotify",
            remotelyAccessible: true, proxyId: "abc123"
        )
        let url = ImageURLBuilder.url(for: image, origin: origin, size: 500)
        #expect(url?.absoluteString == "http://192.168.1.10:8095/imageproxy/abc123?size=512")
    }

    @Test("proxy size normalization rounds up to allowed values")
    func sizeNormalization() {
        #expect(ImageURLBuilder.normalizeProxySize(0) == 0)
        #expect(ImageURLBuilder.normalizeProxySize(80) == 80)
        #expect(ImageURLBuilder.normalizeProxySize(100) == 160)
        #expect(ImageURLBuilder.normalizeProxySize(1024) == 1024)
        #expect(ImageURLBuilder.normalizeProxySize(4000) == 1024)
    }

    @Test("remotely accessible images resolve directly")
    func remoteDirect() {
        let image = MediaItemImage(
            type: .thumb, path: "https://cdn.example.com/a.jpg", provider: "spotify",
            remotelyAccessible: true, proxyId: nil
        )
        let url = ImageURLBuilder.url(for: image, origin: origin, size: 512)
        #expect(url?.absoluteString == "https://cdn.example.com/a.jpg")
    }

    @Test("server-relative paths resolve against the origin")
    func relativeResolution() {
        let url = ImageURLBuilder.url(forRawPath: "/imageproxy/ff00?size=512", origin: origin)
        #expect(url?.absoluteString == "http://192.168.1.10:8095/imageproxy/ff00?size=512")
    }

    @Test("an imageproxy URL on the server's own address is fetched from the origin")
    func imageProxyOnAnotherAddress() {
        let remote = URL(string: "https://music.example.com")!
        let url = ImageURLBuilder.url(
            forRawPath: "http://172.18.0.5:8095/imageproxy/4f0da820?size=0&fmt=jpg", origin: remote
        )
        #expect(
            url?.absoluteString == "https://music.example.com/imageproxy/4f0da820?size=0&fmt=jpg"
        )
        let media = PlayerMedia(imageURL: "http://172.18.0.5:8095/imageproxy/dd11?size=512")
        #expect(
            ImageURLBuilder.artworkURL(item: nil, playerMedia: media, origin: origin)?.absoluteString
                == "http://192.168.1.10:8095/imageproxy/dd11?size=512"
        )
    }

    @Test("non-remote absolute paths without a proxy id are not fetched")
    func nonRemoteRejected() {
        let image = MediaItemImage(
            type: .thumb, path: "http://another-host.local/file.jpg", provider: "filesystem",
            remotelyAccessible: false, proxyId: nil
        )
        #expect(ImageURLBuilder.url(for: image, origin: origin, size: 512) == nil)
    }

    @Test("same-origin detection honours default ports")
    func sameOrigin() {
        #expect(
            ImageURLBuilder.isSameOrigin(
                URL(string: "http://192.168.1.10:8095/imageproxy/x"), as: origin
            )
        )
        #expect(
            ImageURLBuilder.isSameOrigin(
                URL(string: "https://ma.example.com/x"),
                as: URL(string: "https://ma.example.com:443")!
            )
        )
        #expect(
            !ImageURLBuilder.isSameOrigin(URL(string: "http://192.168.1.11:8095/x"), as: origin)
        )
        #expect(
            !ImageURLBuilder.isSameOrigin(URL(string: "https://192.168.1.10:8095/x"), as: origin)
        )
    }

    @Test("live stream artwork has priority over item images")
    func artworkPriority() throws {
        let item = try JSONDecoder().decode(
            QueueItem.self, from: WireFixtures.queueItemJSON.data(using: .utf8)!
        )
        let url = ImageURLBuilder.artworkURL(item: item, playerMedia: nil, origin: origin)
        #expect(url?.absoluteString == "https://radio.example.com/live.jpg")
    }

    @Test("player media image is the last fallback")
    func playerMediaFallback() {
        let media = PlayerMedia(imageURL: "/imageproxy/dd11?size=512")
        let url = ImageURLBuilder.artworkURL(item: nil, playerMedia: media, origin: origin)
        #expect(url?.absoluteString == "http://192.168.1.10:8095/imageproxy/dd11?size=512")
    }
}

@Suite("Marquee timing")
struct MarqueeTimingTests {
    @Test("a line that fits never moves")
    func fittingLineStays() {
        #expect(MarqueeTiming.offset(elapsed: 5, overflow: 0, longestOverflow: 300) == 0)
    }

    @Test("a line waits, then scrolls at constant speed up to its own end")
    func scrollsAfterDelay() {
        #expect(MarqueeTiming.offset(elapsed: 1, overflow: 450, longestOverflow: 450) == 0)
        #expect(MarqueeTiming.offset(elapsed: 3, overflow: 450, longestOverflow: 450) == -45)
        #expect(MarqueeTiming.offset(elapsed: 14, overflow: 450, longestOverflow: 450) == -450)
    }

    @Test("a shorter line holds at its end until the widest line of its group returns")
    func groupReturnsTogether() {
        // The widest line scrolls for 10 s; the cycle is 2 + 10 + 4 + 1 seconds.
        #expect(MarqueeTiming.offset(elapsed: 7, overflow: 45, longestOverflow: 450) == -45)
        #expect(MarqueeTiming.offset(elapsed: 15.9, overflow: 45, longestOverflow: 450) == -45)
        #expect(MarqueeTiming.offset(elapsed: 16.5, overflow: 45, longestOverflow: 450) == -22.5)
        #expect(MarqueeTiming.offset(elapsed: 17.5, overflow: 45, longestOverflow: 450) == 0)
        #expect(MarqueeTiming.offset(elapsed: 20, overflow: 45, longestOverflow: 450) == -45)
    }
}

@MainActor
@Suite("Stopped player")
struct StoppedPlayerTests {
    let now = Date(timeIntervalSince1970: 1_753_221_000)

    /// The entry a server lists for the player's own queue, for a queue that has items.
    static let queueSourceList =
        "[\(WireFixtures.playerSourceJSON(id: "ap1234567890ab", name: "Music Assistant Queue"))]"

    private func makeModel(
        state: String = "idle", mediaType: String = "track", queueItem: String? = nil
    ) -> NowPlayingModel {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        applySnapshot(to: model, state: state, mediaType: mediaType, queueItem: queueItem)
        return model
    }

    private func applySnapshot(
        to model: NowPlayingModel, state: String, mediaType: String = "track",
        queueItem: String? = nil
    ) {
        let player = WireFixtures.playerJSON(
            state: state, sourceList: Self.queueSourceList, currentMediaType: mediaType
        )
        let queue = WireFixtures.playerQueueJSON(
            state: state, elapsed: 120, elapsedTimeLastUpdated: now.timeIntervalSince1970,
            currentItem: queueItem ?? WireFixtures.queueItemJSON
        )
        model.applySnapshot(
            players: [try! JSONDecoder().decode(Player.self, from: Data(player.utf8))],
            queues: [try! JSONDecoder().decode(PlayerQueue.self, from: Data(queue.utf8))],
            now: now
        )
    }

    @Test("a stopped queue keeps showing its item at the position it stopped")
    func stoppedTrackKeepsItem() {
        let model = makeModel()
        let presentation = model.presentation
        #expect(presentation.kind == .playing)
        #expect(presentation.playbackState == .idle)
        #expect(presentation.title == "Live Title")
        #expect(presentation.duration == 300)
        #expect(!presentation.hidesPosition)
        #expect(model.anchor?.elapsed(at: now.addingTimeInterval(60)) == 120)
    }

    @Test("a player without a queue item or media title shows nothing playing")
    func emptyPlayerShowsNothing() {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        let source = WireFixtures.playerSourceJSON(
            id: "ap1234567890ab", canPlayPause: false, canSeek: false, canNextPrevious: false
        )
        let player = WireFixtures.playerJSON(
            state: "idle", sourceList: "[\(source)]", hasCurrentMedia: false
        )
        let queue = WireFixtures.playerQueueJSON(state: "idle", currentItem: nil, items: 0)
        model.applySnapshot(
            players: [try! JSONDecoder().decode(Player.self, from: Data(player.utf8))],
            queues: [try! JSONDecoder().decode(PlayerQueue.self, from: Data(queue.utf8))],
            now: now
        )
        #expect(model.presentation.kind == .nothingPlaying)
    }

    @Test("a stopped track offers Play")
    func stoppedTrackOffersPlay() {
        let center = makeModel().controls.centerControl(playbackState: .idle)
        #expect(center == .init(action: .playPause, isStop: false))
    }

    @Test("a stopped radio station offers Play and shows Live instead of a position")
    func stoppedRadioOffersPlay() {
        let model = makeModel(
            mediaType: "radio", queueItem: TransportCapabilityTests.radioItemJSON
        )
        let center = model.controls.centerControl(playbackState: .idle)
        #expect(center == .init(action: .playPause, isStop: false))
        let presentation = model.presentation
        #expect(presentation.kind == .playing)
        #expect(presentation.playbackState == .idle)
        #expect(presentation.hidesPosition)
        #expect(!presentation.hasProgressBar)
    }

    @Test("stopping keeps the item and offers Play, which shows playing at once")
    func stopThenPlay() {
        let model = makeModel(
            state: "playing", mediaType: "radio",
            queueItem: TransportCapabilityTests.radioItemJSON
        )
        let playing = model.presentation
        #expect(!playing.hidesPosition)
        #expect(model.controls.centerControl(playbackState: .playing)?.action == .stop)

        model.applyOptimistic(.stop, now: Date())
        let stopped = model.presentation
        #expect(stopped.kind == .playing)
        #expect(stopped.title == playing.title)
        #expect(stopped.playbackState == .idle)
        let center = model.controls.centerControl(playbackState: stopped.playbackState)
        #expect(center == .init(action: .playPause, isStop: false))

        model.applyOptimistic(.playPause, now: Date())
        #expect(model.presentation.playbackState == .playing)
        #expect(model.presentation.kind == .playing)
    }

    /// A queue update as the server sends it around a play action.
    private func queueUpdated(
        state: String, playActionInProgress: Bool, queueItem: String? = nil
    ) -> EventMessage {
        let json = WireFixtures.playerQueueJSON(
            state: state, elapsed: 120, elapsedTimeLastUpdated: now.timeIntervalSince1970,
            currentItem: queueItem ?? WireFixtures.queueItemJSON,
            playActionInProgress: playActionInProgress
        )
        return EventMessage(
            event: .queueUpdated, objectId: "ap1234567890ab",
            data: try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        )
    }

    @Test("Play shows playing for as long as the server is starting the queue")
    func playWhileServerStarts() {
        let model = makeModel()
        model.applyOptimistic(.playPause, now: now)
        // The server first reports its play action, with the queue still stopped.
        model.apply(event: queueUpdated(state: "idle", playActionInProgress: true), now: now)
        #expect(model.effectivePlaybackState(now: now) == .playing)
        // A slow start takes longer than the override would last by itself.
        let later = now.addingTimeInterval(60)
        #expect(model.effectivePlaybackState(now: later) == .playing)
        #expect(model.anchor?.elapsed(at: later) == 120)

        model.apply(event: queueUpdated(state: "playing", playActionInProgress: false), now: later)
        #expect(model.optimisticState == nil)
        #expect(model.effectivePlaybackState(now: later) == .playing)
    }

    @Test("a start that fails falls back to stopped")
    func playThatFails() {
        let model = makeModel()
        model.applyOptimistic(.playPause, now: now)
        model.apply(event: queueUpdated(state: "idle", playActionInProgress: true), now: now)
        model.apply(event: queueUpdated(state: "idle", playActionInProgress: false), now: now)
        #expect(model.effectivePlaybackState(now: now) == .idle)
    }

    @Test("Stop shows stopped while the server still reports the playing queue")
    func stopWhileServerStops() {
        let radio = TransportCapabilityTests.radioItemJSON
        let model = makeModel(state: "playing", mediaType: "radio", queueItem: radio)
        model.applyOptimistic(.stop, now: now)
        model.apply(
            event: queueUpdated(state: "playing", playActionInProgress: true, queueItem: radio),
            now: now
        )
        #expect(model.effectivePlaybackState(now: now) == .idle)

        model.apply(
            event: queueUpdated(state: "idle", playActionInProgress: false, queueItem: radio),
            now: now
        )
        #expect(model.optimisticState == nil)
        #expect(model.effectivePlaybackState(now: now) == .idle)
    }

    @Test("a pressed Pause holds the position while the server still reports playing")
    func pauseHoldsPosition() {
        let model = makeModel(state: "playing")
        let pressed = now.addingTimeInterval(2)
        model.applyOptimistic(.playPause, now: pressed)
        let later = pressed.addingTimeInterval(1)
        model.apply(event: queueUpdated(state: "playing", playActionInProgress: true), now: later)
        #expect(model.effectivePlaybackState(now: later) == .paused)
        #expect(model.anchor?.elapsed(at: later.addingTimeInterval(30)) == 122)
    }

    @Test("a press the server never answered does not come back with a later play action")
    func expiredPressStaysGone() {
        let model = makeModel(state: "playing")
        model.applyOptimistic(.playPause, now: now)
        #expect(model.effectivePlaybackState(now: now) == .paused)

        let later = now.addingTimeInterval(NowPlayingModel.optimisticLifetime + 1)
        model.apply(event: queueUpdated(state: "playing", playActionInProgress: true), now: later)
        #expect(model.optimisticState == nil)
        #expect(model.effectivePlaybackState(now: later) == .playing)
    }

    @Test("a press during a play action lasts until that action ends")
    func pressDuringPlayAction() {
        let model = makeModel()
        // Another client starts the queue; the server is still working on it.
        model.apply(event: queueUpdated(state: "idle", playActionInProgress: true), now: now)
        model.applyOptimistic(.playPause, now: now)
        let later = now.addingTimeInterval(60)
        #expect(model.effectivePlaybackState(now: later) == .playing)

        model.apply(event: queueUpdated(state: "idle", playActionInProgress: false), now: later)
        #expect(model.effectivePlaybackState(now: later) == .idle)
    }

    @Test("a pressed state ends with its player")
    func pressEndsWithPlayer() {
        let model = makeModel()
        model.applyOptimistic(.playPause, now: now)
        model.apply(event: queueUpdated(state: "idle", playActionInProgress: true), now: now)
        model.apply(
            event: EventMessage(event: .playerRemoved, objectId: "ap1234567890ab"), now: now
        )
        #expect(model.optimisticState == nil)
        #expect(model.effectivePlaybackState(now: now) == .idle)
    }

    @Test("a pressed state ends when its player is no longer available")
    func pressEndsWhenUnavailable() {
        let model = makeModel()
        model.applyOptimistic(.playPause, now: now)
        model.apply(event: queueUpdated(state: "idle", playActionInProgress: true), now: now)
        let player = WireFixtures.playerJSON(
            state: "idle", available: false, sourceList: Self.queueSourceList
        )
        model.apply(
            event: EventMessage(
                event: .playerUpdated, objectId: "ap1234567890ab",
                data: try! JSONDecoder().decode(JSONValue.self, from: Data(player.utf8))
            ),
            now: now
        )
        #expect(model.optimisticState == nil)
    }

    @Test("a snapshot drops the pressed state and takes the server's running position")
    func snapshotDropsPressedState() {
        let model = makeModel(state: "playing")
        model.applyOptimistic(.playPause, now: now)
        applySnapshot(to: model, state: "playing")
        #expect(model.optimisticState == nil)
        #expect(model.anchor?.elapsed(at: now.addingTimeInterval(30)) == 150)
    }

    @Test("a radio station shows Live until it really plays")
    func radioLiveUntilItPlays() {
        let radio = TransportCapabilityTests.radioItemJSON
        let model = makeModel(mediaType: "radio", queueItem: radio)
        model.applyOptimistic(.playPause, now: Date())
        #expect(model.presentation.playbackState == .playing)
        #expect(model.presentation.hidesPosition)

        model.apply(
            event: queueUpdated(state: "playing", playActionInProgress: false, queueItem: radio),
            now: Date()
        )
        #expect(!model.presentation.hidesPosition)
    }
}
