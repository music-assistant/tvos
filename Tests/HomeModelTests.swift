import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
@Suite("Home model")
struct HomeModelTests {
    private static let serverInfo = try! JSONDecoder().decode(
        ServerInfo.self, from: Data(WireFixtures.serverInfoJSON.utf8)
    )
    private static let connected = MASessionStatus.connected(
        serverInfo: serverInfo,
        auth: AuthOutcome(
            mode: .durable, token: "t", user: MAUser(username: "alex", displayName: "Alex")
        )
    )

    private func player(_ id: String, _ name: String, state: String) -> Player {
        let json = WireFixtures.playerJSON(playerId: id, state: state, name: name)
        return try! JSONDecoder().decode(Player.self, from: Data(json.utf8))
    }

    private func queue(_ id: String, state: String) -> PlayerQueue {
        let json = WireFixtures.playerQueueJSON(queueId: id, state: state)
        return try! JSONDecoder().decode(PlayerQueue.self, from: Data(json.utf8))
    }

    @Test("connecting stays connecting until several attempts in a row failed")
    func unreachableBeforeFirstConnect() {
        let home = HomeModel()
        #expect(home.connection == .connecting)
        for attempt in 0..<(HomeModel.unreachableAfterAttempts - 1) {
            home.apply(.reconnecting(attempt: attempt, delay: 1))
            #expect(home.connection == .connecting)
        }
        home.apply(.reconnecting(attempt: HomeModel.unreachableAfterAttempts - 1, delay: 4))
        #expect(home.connection == .unreachable)
        home.apply(.connecting(attempt: HomeModel.unreachableAfterAttempts))
        #expect(home.connection == .unreachable)
        home.apply(Self.connected)
        #expect(home.connection == .connected)
        #expect(home.userName == "Alex")
    }

    @Test("a dropped connection reads as reconnecting, then unreachable")
    func reconnectingAfterDrop() {
        let home = HomeModel()
        home.apply(Self.connected)
        home.apply(.reconnecting(attempt: 0, delay: 1))
        #expect(home.connection == .reconnecting)
        home.apply(.connecting(attempt: 1))
        #expect(home.connection == .reconnecting)
        home.apply(.reconnecting(attempt: HomeModel.unreachableAfterAttempts - 1, delay: 4))
        #expect(home.connection == .unreachable)
    }

    @Test("a refused sign-in reads as such, not as an unreachable server")
    func signInFailed() {
        let home = HomeModel()
        home.apply(.stopped(.authFailed("no credentials available for this server")))
        #expect(home.connection == .signInFailed)
    }

    @Test("Party and Music Quiz follow the loaded providers")
    func features() {
        let home = HomeModel()
        #expect(!home.hasParty && !home.hasMusicQuiz)
        home.applyProviders([ProviderInstance(domain: "party"), ProviderInstance(domain: "spotify")])
        #expect(home.hasParty && !home.hasMusicQuiz)
        home.applyProviders([ProviderInstance(domain: "music_quiz")])
        #expect(!home.hasParty && home.hasMusicQuiz)
    }

    @Test("focus starts on the first playing player in alphabetical order")
    func preferredFocusPlaying() {
        let home = HomeModel()
        #expect(home.preferredFocus == nil)
        home.players.applySnapshot(
            players: [
                player("a", "Attic", state: "idle"),
                player("p", "Patio", state: "playing"),
                player("k", "Kitchen", state: "playing"),
            ],
            queues: [queue("a", state: "idle"), queue("p", state: "playing"), queue("k", state: "playing")]
        )
        #expect(home.playerEntries.map(\.name) == ["Attic", "Kitchen", "Patio"])
        #expect(home.preferredFocus == .player("k"))
    }

    @Test("this device comes first, the other players stay alphabetical")
    func thisDeviceFirst() throws {
        let tv = try JSONDecoder().decode(
            Player.self,
            from: Data(
                WireFixtures.playerJSON(
                    playerId: "tv", state: "idle", name: "TV Room",
                    identifiers: WireFixtures.airplayIdentifiersJSON(ipAddress: "192.0.2.31")
                ).utf8
            )
        )
        let home = HomeModel()
        home.players.applySnapshot(
            players: [player("p", "Patio", state: "idle"), tv, player("a", "Attic", state: "idle")],
            queues: [], deviceAddresses: Set([RoutableIPAddress("192.0.2.31")].compactMap { $0 })
        )
        #expect(home.playerEntries.map(\.name) == ["TV Room", "Attic", "Patio"])
        #expect(home.playerEntries.map(\.isThisDevice) == [true, false, false])
    }

    @Test("without a playing player focus starts on the first one")
    func preferredFocusFirst() {
        let home = HomeModel()
        home.players.applySnapshot(
            players: [player("o", "Office", state: "idle"), player("b", "Bedroom", state: "idle")],
            queues: [queue("o", state: "idle"), queue("b", state: "paused")]
        )
        #expect(home.preferredFocus == .player("b"))
    }

    @Test("focus returns to what was opened last while it is still on screen")
    func preferredFocusLastOpened() {
        let home = HomeModel()
        home.players.applySnapshot(
            players: [player("k", "Kitchen", state: "playing")], queues: [queue("k", state: "playing")]
        )
        home.lastOpened = .party
        #expect(home.preferredFocus == .player("k"))
        home.applyProviders([ProviderInstance(domain: "party")])
        #expect(home.preferredFocus == .party)
        home.lastOpened = .player("gone")
        #expect(home.preferredFocus == .player("k"))
    }

    @Test("search results play on the choice, this device, the last opened, a playing or the first player")
    func searchPlayer() throws {
        func player(_ id: String, address: String? = nil) throws -> Player {
            let identifiers = address.map { WireFixtures.airplayIdentifiersJSON(ipAddress: $0) }
            let json = identifiers.map {
                WireFixtures.playerJSON(playerId: id, state: "idle", name: id, identifiers: $0)
            } ?? WireFixtures.playerJSON(playerId: id, state: "idle", name: id)
            return try JSONDecoder().decode(Player.self, from: Data(json.utf8))
        }
        let address = "192.0.2.31"
        let home = HomeModel()
        #expect(home.searchPlayer(chosenId: "choice") == nil)

        // Alphabetical, so each rule has to skip the players before it.
        home.players.applySnapshot(
            players: [try player("a-first"), try player("b-playing"), try player("c-opened")],
            queues: [queue("b-playing", state: "idle")]
        )
        #expect(home.searchPlayer(chosenId: nil)?.playerId == "a-first")
        home.players.applySnapshot(
            players: [try player("a-first"), try player("b-playing"), try player("c-opened")],
            queues: [queue("b-playing", state: "playing")]
        )
        #expect(home.searchPlayer(chosenId: nil)?.playerId == "b-playing")
        home.lastOpenedPlayerId = "c-opened"
        #expect(home.searchPlayer(chosenId: nil)?.playerId == "c-opened")
        home.players.applySnapshot(
            players: [
                try player("a-first"), try player("b-playing"), try player("c-opened"),
                try player("d-choice"), try player("e-tv", address: address),
            ],
            queues: [queue("b-playing", state: "playing")],
            deviceAddresses: Set([RoutableIPAddress(address)].compactMap { $0 })
        )
        #expect(home.searchPlayer(chosenId: nil)?.playerId == "e-tv")
        #expect(home.searchPlayer(chosenId: "d-choice")?.playerId == "d-choice")

        // A choice that left the list falls back to the default.
        home.players.apply(event: try removal(of: "d-choice"))
        #expect(home.searchPlayer(chosenId: "d-choice")?.playerId == "e-tv")
        home.lastOpenedPlayerId = "gone"
        home.players.apply(event: try removal(of: "e-tv"))
        #expect(home.searchPlayer(chosenId: "d-choice")?.playerId == "b-playing")
    }

    private func removal(of playerId: String) throws -> EventMessage {
        let json = WireFixtures.eventJSON(event: "player_removed", objectId: playerId, data: "null")
        return try JSONDecoder().decode(EventMessage.self, from: Data(json.utf8))
    }
}
