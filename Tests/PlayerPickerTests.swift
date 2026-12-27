import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
@Suite("Player picker model")
struct PlayerPickerModelTests {
    private func decodePlayer(_ json: String) -> Player {
        try! JSONDecoder().decode(Player.self, from: Data(json.utf8))
    }

    private func decodeQueue(_ json: String) -> PlayerQueue {
        try! JSONDecoder().decode(PlayerQueue.self, from: Data(json.utf8))
    }

    private func jsonValue(_ json: String) -> JSONValue {
        try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    }

    private func makePopulatedModel() -> PlayerPickerModel {
        let model = PlayerPickerModel()
        model.applySnapshot(
            players: [
                decodePlayer(WireFixtures.playerJSON(playerId: "kitchen", name: "Kitchen")),
                decodePlayer(
                    WireFixtures.playerJSON(
                        playerId: "bedroom", name: "Bedroom", hasCurrentMedia: false
                    )
                ),
                decodePlayer(
                    WireFixtures.playerJSON(playerId: "hidden", name: "Hidden", hideInUI: true)
                ),
                decodePlayer(
                    WireFixtures.playerJSON(playerId: "raop", name: "Wrapped", type: "protocol")
                ),
                decodePlayer(
                    WireFixtures.playerJSON(playerId: "matrix", name: "Matrix", type: "visualizer")
                ),
                decodePlayer(
                    WireFixtures.playerJSON(playerId: "knob", name: "Knob", type: "controller")
                ),
                decodePlayer(
                    WireFixtures.playerJSON(playerId: "linein", name: "Line In", type: "source")
                ),
                decodePlayer(
                    WireFixtures.playerJSON(playerId: "mc", name: "Zone", type: "multi_channel")
                ),
                decodePlayer(
                    WireFixtures.playerJSON(playerId: "offline", name: "Offline", available: false)
                ),
            ],
            queues: [decodeQueue(WireFixtures.playerQueueJSON(queueId: "kitchen"))]
        )
        return model
    }

    @Test("the list filters to available, visible, audio-playing players, sorted by name")
    func filteringAndSorting() {
        let model = makePopulatedModel()
        let entries = model.entries(selectedPlayerId: nil)
        #expect(entries.map(\.playerId) == ["bedroom", "kitchen", "mc"])
        #expect(model.hasSnapshot)
    }

    @Test("entries carry the queue's playing state and now-playing line")
    func entryDetails() {
        let model = makePopulatedModel()
        let kitchen = model.entries(selectedPlayerId: nil).first { $0.playerId == "kitchen" }
        #expect(kitchen?.playbackState == .playing)
        // Live stream metadata has priority, matching the Now Playing screen.
        #expect(kitchen?.nowPlayingLine == "Live Artist — Live Title")
        let bedroom = model.entries(selectedPlayerId: nil).first { $0.playerId == "bedroom" }
        #expect(bedroom?.nowPlayingLine == nil)
    }

    @Test("entries carry the title, artist and artwork a home screen card shows")
    func entryCardDetails() {
        let model = makePopulatedModel()
        let origin = URL(string: "http://192.168.1.10:8095")!
        let kitchen = model.entries(selectedPlayerId: nil).first { $0.playerId == "kitchen" }
        #expect(kitchen?.title == "Live Title")
        #expect(kitchen?.artist == "Live Artist")
        #expect(kitchen?.artworkURL(origin: origin, size: 512) != nil)
        let bedroom = model.entries(selectedPlayerId: nil).first { $0.playerId == "bedroom" }
        #expect(bedroom?.title == nil)
        #expect(bedroom?.artworkURL(origin: origin, size: 512) == nil)
    }

    @Test("a player is on something while it plays or pauses a title")
    func entryActive() {
        func entry(_ state: PlaybackState, title: String?) -> PlayerListEntry {
            PlayerListEntry(
                playerId: "p", name: "P", playbackState: state, title: title, artist: nil,
                currentItem: nil, currentMedia: nil
            )
        }
        #expect(entry(.playing, title: "Song").isActive)
        #expect(entry(.paused, title: "Song").isActive)
        #expect(!entry(.idle, title: "Song").isActive)
        #expect(!entry(.playing, title: nil).isActive)
    }

    @Test("VoiceOver hears a player's state, then what it is on")
    func entrySpokenStatus() {
        func status(_ state: PlaybackState, title: String?, artist: String? = nil) -> String {
            PlayerListEntry(
                playerId: "p", name: "P", playbackState: state, title: title, artist: artist,
                currentItem: nil, currentMedia: nil
            ).accessibilityStatus
        }
        #expect(status(.playing, title: "Song", artist: "Artist") == "Playing, Song, Artist")
        #expect(status(.paused, title: "Song") == "Paused, Song")
        #expect(status(.playing, title: nil) == "Playing")
        #expect(status(.idle, title: "Song") == "Not playing")
    }

    @Test("a player on an external source shows what the player reports, not its idle queue")
    func entryFromPlayerMedia() {
        let model = PlayerPickerModel()
        model.applySnapshot(
            players: [
                decodePlayer(
                    WireFixtures.playerJSON(
                        playerId: "den", activeSource: "spotify_connect", name: "Den"
                    )
                )
            ],
            // The server keeps the player's own queue, inactive and idle, with its last item.
            queues: [
                decodeQueue(
                    WireFixtures.playerQueueJSON(queueId: "den", state: "idle", active: false)
                )
            ]
        )
        let origin = URL(string: "http://192.0.2.10:8095")!
        let den = model.entries(selectedPlayerId: nil).first
        #expect(den?.playbackState == .playing)
        #expect(den?.title == "Song Title")
        #expect(den?.artist == "Artist One")
        #expect(den?.nowPlayingLine == "Artist One — Song Title")
        #expect(
            den?.artworkURL(origin: origin, size: 512)
                == URL(string: "http://192.0.2.10:8095/imageproxy/cc33dd44?size=512")
        )
    }

    @Test("a player that moves to an external source shows what it reports, without a queue update")
    func externalSourceAfterPlayerUpdate() {
        let model = PlayerPickerModel()
        model.applySnapshot(
            players: [
                decodePlayer(WireFixtures.playerJSON(playerId: "den", state: "idle", name: "Den"))
            ],
            // Stopped earlier: the queue keeps its last item and stays active and idle.
            queues: [decodeQueue(WireFixtures.playerQueueJSON(queueId: "den", state: "idle"))]
        )
        #expect(model.entries(selectedPlayerId: nil).first?.playbackState == .idle)

        model.apply(
            event: EventMessage(
                event: .playerUpdated, objectId: "den",
                data: jsonValue(
                    WireFixtures.playerJSON(
                        playerId: "den", activeSource: "spotify_connect", name: "Den"
                    )
                )
            )
        )
        let den = model.entries(selectedPlayerId: nil).first
        #expect(den?.playbackState == .playing)
        #expect(den?.nowPlayingLine == "Artist One — Song Title")
    }

    @Test("a synced player shows the queue of its group leader")
    func syncedPlayerFollowsLeader() {
        let model = PlayerPickerModel()
        model.applySnapshot(
            players: [
                decodePlayer(WireFixtures.playerJSON(playerId: "kitchen", name: "Kitchen")),
                decodePlayer(
                    WireFixtures.playerJSON(
                        playerId: "bedroom", activeSource: "kitchen", syncedTo: "kitchen",
                        name: "Bedroom", hasCurrentMedia: false
                    )
                ),
            ],
            queues: [
                decodeQueue(WireFixtures.playerQueueJSON(queueId: "kitchen")),
                decodeQueue(
                    WireFixtures.playerQueueJSON(queueId: "bedroom", state: "idle", active: false)
                ),
            ]
        )
        let bedroom = model.entries(selectedPlayerId: "bedroom").first { $0.playerId == "bedroom" }
        #expect(bedroom?.playbackState == .playing)
        #expect(bedroom?.nowPlayingLine == "Live Artist — Live Title")
    }

    @Test("the displayed player stays listed even when it stops passing the filter")
    func selectedPlayerAlwaysListed() {
        let model = makePopulatedModel()
        let entries = model.entries(selectedPlayerId: "offline")
        #expect(entries.map(\.playerId) == ["bedroom", "kitchen", "offline", "mc"])
    }

    @Test("a player that plays along with a group or another player is left out, unless displayed")
    func groupedPlayersLeftOut() {
        let model = PlayerPickerModel()
        model.applySnapshot(
            players: [
                decodePlayer(
                    WireFixtures.playerJSON(playerId: "group", name: "Group", type: "group")
                ),
                decodePlayer(
                    WireFixtures.playerJSON(
                        playerId: "member", activeGroup: "group", name: "Member"
                    )
                ),
                decodePlayer(WireFixtures.playerJSON(playerId: "leader", name: "Leader")),
                decodePlayer(
                    WireFixtures.playerJSON(playerId: "synced", syncedTo: "leader", name: "Synced")
                ),
            ],
            queues: []
        )
        #expect(model.entries(selectedPlayerId: nil).map(\.playerId) == ["group", "leader"])
        #expect(
            model.entries(selectedPlayerId: "member").map(\.playerId)
                == ["group", "leader", "member"]
        )
        #expect(
            model.entries(selectedPlayerId: "synced").map(\.playerId)
                == ["group", "leader", "synced"]
        )
    }

    @Test("a player counts the other available players synced to it, a group player none")
    func syncedPlayerCount() {
        let model = PlayerPickerModel()
        model.applySnapshot(
            players: [
                decodePlayer(
                    WireFixtures.playerJSON(
                        playerId: "leader",
                        groupMembers: ["leader", "synced-1", "synced-2", "offline", "unknown"],
                        name: "Leader"
                    )
                ),
                decodePlayer(WireFixtures.playerJSON(playerId: "synced-1", syncedTo: "leader")),
                decodePlayer(WireFixtures.playerJSON(playerId: "synced-2", syncedTo: "leader")),
                decodePlayer(
                    WireFixtures.playerJSON(
                        playerId: "offline", syncedTo: "leader", available: false
                    )
                ),
                decodePlayer(
                    WireFixtures.playerJSON(
                        playerId: "group", groupMembers: ["member"], name: "Group", type: "group"
                    )
                ),
                decodePlayer(WireFixtures.playerJSON(playerId: "member", activeGroup: "group")),
                decodePlayer(WireFixtures.playerJSON(playerId: "single", name: "Single")),
            ],
            queues: []
        )
        let entries = model.entries(selectedPlayerId: nil)
        #expect(entries.map(\.name) == ["Group", "Leader", "Single"])
        #expect(entries.map(\.syncedPlayerCount) == [0, 2, 0])
        #expect(entries.map(\.accessibilityName) == ["Group", "Leader +2", "Single"])
    }

    @Test("player_added and player_removed keep the list live")
    func playerAddedRemoved() {
        let model = makePopulatedModel()
        model.apply(
            event: EventMessage(
                event: .playerAdded, objectId: "attic",
                data: jsonValue(WireFixtures.playerJSON(playerId: "attic", name: "Attic"))
            )
        )
        #expect(model.entries(selectedPlayerId: nil).map(\.playerId).contains("attic"))
        model.apply(event: EventMessage(event: .playerRemoved, objectId: "kitchen"))
        let entries = model.entries(selectedPlayerId: nil)
        #expect(!entries.map(\.playerId).contains("kitchen"))
        #expect(model.queues["kitchen"] == nil)
    }

    @Test("player_updated availability changes move players in and out of the list")
    func playerUpdatedAvailability() {
        let model = makePopulatedModel()
        model.apply(
            event: EventMessage(
                event: .playerUpdated, objectId: "offline",
                data: jsonValue(WireFixtures.playerJSON(playerId: "offline", name: "Offline"))
            )
        )
        #expect(model.entries(selectedPlayerId: nil).map(\.playerId).contains("offline"))
    }

    @Test("queue_updated refreshes an entry's now-playing line")
    func queueUpdatedRefreshesLine() {
        let model = makePopulatedModel()
        model.apply(
            event: EventMessage(
                event: .queueUpdated, objectId: "bedroom",
                data: jsonValue(WireFixtures.playerQueueJSON(queueId: "bedroom"))
            )
        )
        let bedroom = model.entries(selectedPlayerId: nil).first { $0.playerId == "bedroom" }
        #expect(bedroom?.nowPlayingLine == "Live Artist — Live Title")
    }

    @Test("a player-filtered (guest) session yields just the permitted player")
    func guestFilteredList() {
        let model = PlayerPickerModel()
        model.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON(playerId: "only", name: "Only"))],
            queues: []
        )
        #expect(model.entries(selectedPlayerId: "only").map(\.playerId) == ["only"])
    }
}

@MainActor
@Suite("This device in the player list")
struct ThisDeviceTests {
    private static let address = "192.0.2.31"

    /// A player as the server's AirPlay provider reports it at `ipAddress`.
    private func airplayPlayer(
        _ id: String, _ name: String, ipAddress: String = address, available: Bool = true,
        syncedTo: String? = nil, groupMembers: [String] = [], hideInUI: Bool = false
    ) -> Player {
        decode(
            WireFixtures.playerJSON(
                playerId: id, syncedTo: syncedTo, groupMembers: groupMembers, name: name,
                available: available, hideInUI: hideInUI,
                identifiers: WireFixtures.airplayIdentifiersJSON(ipAddress: ipAddress)
            )
        )
    }

    /// A player of another protocol on the same address, such as a DLNA renderer.
    private func otherPlayer(_ id: String, _ name: String) -> Player {
        decode(
            WireFixtures.playerJSON(
                playerId: id, name: name,
                identifiers: #"{"uuid":"4d1f0c52","ip_address":"\#(Self.address)"}"#
            )
        )
    }

    private func decode(_ json: String) -> Player {
        try! JSONDecoder().decode(Player.self, from: Data(json.utf8))
    }

    private func model(
        _ players: [Player], addresses: [String] = [address]
    ) -> PlayerPickerModel {
        let model = PlayerPickerModel()
        model.applySnapshot(
            players: players, queues: [],
            deviceAddresses: Set(addresses.compactMap(RoutableIPAddress.init))
        )
        return model
    }

    private func updated(_ player: Player) throws -> EventMessage {
        let data = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(player))
        return EventMessage(event: .playerUpdated, objectId: player.playerId, data: data)
    }

    @Test("the player with an address of this device is listed first, the others by name")
    func listedFirst() {
        let model = model([
            airplayPlayer("attic", "Attic", ipAddress: "192.0.2.32"),
            airplayPlayer("tv", "TV Room"),
            airplayPlayer("patio", "Patio", ipAddress: "192.0.2.33"),
        ])
        #expect(model.thisDevicePlayerId == "tv")
        let entries = model.entries(selectedPlayerId: "patio")
        #expect(entries.map(\.playerId) == ["tv", "attic", "patio"])
        #expect(entries.map(\.isThisDevice) == [true, false, false])
    }

    @Test("without a player on an address of this device the list stays by name")
    func noMatch() {
        let players = [airplayPlayer("tv", "TV Room"), airplayPlayer("attic", "Attic")]
        for addresses in [[], ["192.0.2.99"]] {
            let model = model(players, addresses: addresses)
            #expect(model.thisDevicePlayerId == nil)
            let entries = model.entries(selectedPlayerId: nil)
            #expect(entries.map(\.playerId) == ["attic", "tv"])
            #expect(entries.map(\.isThisDevice) == [false, false])
        }
    }

    @Test("two players that match leave no this device")
    func twoMatches() {
        let model = model([
            airplayPlayer("tv", "TV Room"),
            airplayPlayer("wired", "TV Room (wired)", ipAddress: "2001:db8::31"),
            airplayPlayer("attic", "Attic", ipAddress: "192.0.2.32"),
        ], addresses: [Self.address, "2001:db8::31"])
        #expect(model.thisDevicePlayerId == nil)
        #expect(model.entries(selectedPlayerId: nil).map(\.playerId) == ["attic", "tv", "wired"])
    }

    @Test("an unavailable player and one without an AirPlay id do not count")
    func rejectedPlayers() {
        let rejected = [
            airplayPlayer("old", "Old TV", available: false), otherPlayer("dlna", "DLNA TV"),
        ]
        #expect(model(rejected).thisDevicePlayerId == nil)
        #expect(model(rejected + [airplayPlayer("tv", "TV Room")]).thisDevicePlayerId == "tv")
    }

    @Test("this device follows players that move to and from its address")
    func followsPlayerUpdates() throws {
        let model = model([
            airplayPlayer("tv", "TV Room", ipAddress: "192.0.2.32"),
            airplayPlayer("attic", "Attic", ipAddress: "192.0.2.33"),
        ])
        #expect(model.thisDevicePlayerId == nil)
        model.apply(event: try updated(airplayPlayer("tv", "TV Room")))
        #expect(model.thisDevicePlayerId == "tv")
        model.apply(event: try updated(airplayPlayer("tv", "TV Room", available: false)))
        #expect(model.thisDevicePlayerId == nil)
        model.apply(event: try updated(airplayPlayer("tv", "TV Room")))
        model.apply(event: EventMessage(event: .playerRemoved, objectId: "tv"))
        #expect(model.thisDevicePlayerId == nil)
    }

    @Test("this device is left out of the list like any other player")
    func visibilityRules() {
        let attic = airplayPlayer("attic", "Attic", ipAddress: "192.0.2.32")
        for tv in [
            airplayPlayer("tv", "TV Room", syncedTo: "attic"),
            airplayPlayer("tv", "TV Room", hideInUI: true),
        ] {
            let model = model([attic, tv])
            #expect(model.thisDevicePlayerId == "tv")
            #expect(model.entries(selectedPlayerId: nil).map(\.playerId) == ["attic"])
            #expect(model.entries(selectedPlayerId: "tv").map(\.playerId) == ["tv", "attic"])
        }
    }

    @Test("VoiceOver says which player is this device, after its name and synced players")
    func accessibilityName() {
        let model = model([
            airplayPlayer("tv", "TV Room", groupMembers: ["tv", "attic"]),
            airplayPlayer("attic", "Attic", ipAddress: "192.0.2.32", syncedTo: "tv"),
            airplayPlayer("patio", "Patio", ipAddress: "192.0.2.33"),
        ])
        #expect(
            model.entries(selectedPlayerId: nil).map(\.accessibilityName)
                == ["TV Room +1, This device", "Patio"]
        )
    }
}

@MainActor
@Suite("Player switching")
struct PlayerSwitchingTests {
    let now = Date(timeIntervalSince1970: 1_753_221_000)

    private func makeAppState() -> AppState {
        AppState(
            tokenStore: InMemoryTokenStore(),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        )
    }

    private func jsonValue(_ json: String) -> JSONValue {
        try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    }

    @Test("selecting another player swaps in a fresh model")
    func selectSwapsModel() {
        let appState = makeAppState()
        appState.selectPlayer("player-a")
        let first = appState.nowPlaying
        #expect(first?.playerId == "player-a")
        appState.selectPlayer("player-b")
        #expect(appState.nowPlaying !== first)
        #expect(appState.nowPlaying?.playerId == "player-b")
    }

    @Test("re-selecting the displayed player keeps the model")
    func sameSelectionKeepsModel() {
        let appState = makeAppState()
        appState.selectPlayer("player-a")
        let model = appState.nowPlaying
        appState.selectPlayer("player-a")
        #expect(appState.nowPlaying === model)
    }

    @Test("events after a switch no longer reach the detached model")
    func staleEventsRejected() {
        let appState = makeAppState()
        appState.selectPlayer("player-a")
        guard let first = appState.nowPlaying else {
            Issue.record("expected a model")
            return
        }
        first.applySnapshot(
            players: [
                try! JSONDecoder().decode(
                    Player.self, from: Data(WireFixtures.playerJSON(playerId: "player-a").utf8)
                )
            ],
            queues: [
                try! JSONDecoder().decode(
                    PlayerQueue.self,
                    from: Data(WireFixtures.playerQueueJSON(queueId: "player-a").utf8)
                )
            ],
            now: now
        )
        appState.selectPlayer("player-b")
        // An event for the old player is routed to the new model only, which
        // ignores it (different player, no snapshot); the old one stays frozen.
        appState.applyServerEvent(
            EventMessage(event: .queueTimeUpdated, objectId: "player-a", data: .double(200)),
            now: now.addingTimeInterval(1)
        )
        #expect(first.anchor?.elapsed == 42.5)
        #expect(appState.nowPlaying?.hasSnapshot == false)
        #expect(appState.nowPlaying?.anchor == nil)
    }
}
