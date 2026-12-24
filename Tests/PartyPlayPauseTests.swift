import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

/// Records each command sent and answers with null.
private actor RecordingServer: MACommandSending {
    private(set) var sent: [(command: String, args: [String: JSONValue]?)] = []

    func rawRequest(_ command: String, args: [String: JSONValue]?) async throws -> JSONValue {
        sent.append((command, args))
        return .null
    }
}

@MainActor
@Suite("Party Play/Pause remote button")
struct PartyPlayPauseTests {
    private static let partyPlayerId = "ap1234567890ab"

    private static let serverInfo = ServerInfo(
        serverId: "srv1", serverVersion: "2.14.0",
        schemaVersion: 38, minSupportedSchemaVersion: 28
    )

    /// An app state showing the Party dashboard, signed in with `role`.
    private func makeAppState(role: String = "user") -> AppState {
        let appState = AppState(
            tokenStore: InMemoryTokenStore(),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
            identityProbe: ServerIdentityProbe(http: FailingHTTPGetter())
        )
        guard let url = URL(string: Fixtures.partyLaunchURI),
            case .show(let intent) = LaunchIntentParser.parse(url)
        else { fatalError("fixture must parse") }
        appState.routerShowDashboard(intent, generation: UUID())
        appState.handleSessionStatus(
            .connected(
                serverInfo: Self.serverInfo,
                auth: AuthOutcome(
                    mode: .guest, token: "jwt", user: MAUser(userId: "u1", role: role)
                )
            )
        )
        return appState
    }

    private func decode<T: Decodable>(_ json: String) -> T {
        try! JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    /// Bind the party to its player and give it a snapshot in `state`.
    @discardableResult
    private func bindParty(_ appState: AppState, state: String) -> NowPlayingModel {
        let party = appState.partyDashboard!
        let playback = party.bindPlayback(playerId: Self.partyPlayerId)
        playback.applySnapshot(
            players: [decode(WireFixtures.playerJSON(state: state))],
            queues: [decode(WireFixtures.playerQueueJSON(state: state))],
            now: Date()
        )
        return playback
    }

    @Test("a paused party resumes")
    func pausedResumes() {
        let appState = makeAppState()
        let playback = bindParty(appState, state: "paused")
        appState.sendPartyPlayPause()
        #expect(playback.effectivePlaybackState(now: Date()) == .playing)
    }

    @Test("a playing party pauses, and the next press resumes it")
    func playingPausesThenResumes() {
        let appState = makeAppState()
        let playback = bindParty(appState, state: "playing")
        appState.sendPartyPlayPause()
        #expect(playback.effectivePlaybackState(now: Date()) == .paused)
        appState.sendPartyPlayPause()
        #expect(playback.effectivePlaybackState(now: Date()) == .playing)
    }

    @Test("a guest viewer cannot control the party")
    func guestIsInert() {
        let appState = makeAppState(role: "guest")
        let playback = bindParty(appState, state: "paused")
        appState.sendPartyPlayPause()
        #expect(!appState.canControlPlayers)
        #expect(playback.effectivePlaybackState(now: Date()) == .paused)
    }

    @Test("nothing happens without a party player")
    func noPartyPlayerIsInert() {
        let appState = makeAppState()
        #expect(appState.partyDashboard?.playback == nil)
        appState.sendPartyPlayPause()
        #expect(appState.partyDashboard?.playback == nil)
    }

    @Test("the press goes to the party queue, not to Now Playing's player")
    func targetsPartyQueue() {
        let appState = makeAppState()
        let playback = bindParty(appState, state: "paused")
        // A Now Playing model for another player must be left alone.
        appState.selectPlayer("other-player")
        let before = appState.nowPlaying?.effectivePlaybackState(now: Date())
        appState.sendPartyPlayPause()
        #expect(playback.effectivePlaybackState(now: Date()) == .playing)
        #expect(appState.nowPlaying?.effectivePlaybackState(now: Date()) == before)
        #expect(before != .playing)
        #expect(playback.targetQueueId == Self.partyPlayerId)
    }

    @Test("a transport action is sent as a command for the given player")
    func dispatchSendsCommandForTarget() async {
        let server = RecordingServer()
        await AppState.dispatch(.playPause, targetId: Self.partyPlayerId, over: server)
        await AppState.dispatch(.stop, targetId: Self.partyPlayerId, over: server)
        let commands: [String] = await server.sent.map(\.command)
        let targets: [JSONValue?] = await server.sent.map { $0.args?["player_id"] }
        let expected: JSONValue? = .string(Self.partyPlayerId)
        #expect(commands == ["players/cmd/play_pause", "players/cmd/stop"])
        #expect(targets == [expected, expected])
    }
}
