import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
@Suite("Screen gallery scenes")
struct GallerySceneTests {
    let now = Date(timeIntervalSince1970: 1_753_221_000)

    private func makeAppState() -> AppState {
        AppState(
            tokenStore: InMemoryTokenStore(),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        )
    }

    @Test("every scene builds its state from the fixtures", arguments: GalleryScene.allCases)
    func sceneBuilds(scene: GalleryScene) throws {
        let state = try scene.makeState(now: now)
        switch scene {
        case .setupServers:
            #expect(state.discoveredServers.count == 2)
        case .setupSignIn:
            #expect(state.pendingServer != nil)
        case .idle, .connecting, .error, .unsupported:
            #expect(state.nowPlaying == nil)
        case .nowPlaying, .nowPlayingTransport, .nowPlayingPicker, .nowPlayingGuest,
            .reconnecting, .nowPlayingLongTitle:
            let model = try #require(state.nowPlaying)
            #expect(model.presentation.kind == .playing)
            #expect(model.presentation.playbackState == .playing)
            #expect(model.presentation.upNext != nil)
            #expect(model.artworkURL(origin: GalleryFixtures.origin) != nil)
            #expect(model.anchor?.elapsed(at: now) ?? 0 > 0)
            #expect(state.playerPicker?.entries(selectedPlayerId: model.playerId).count == 5)
            #expect(state.canControlPlayers == (scene != .nowPlayingGuest))
        case .nowPlayingPaused:
            #expect(state.nowPlaying?.presentation.playbackState == .paused)
        case .nowPlayingNothing:
            #expect(state.nowPlaying?.presentation.kind == .nothingPlaying)
        case .nowPlayingRadio:
            let model = try #require(state.nowPlaying)
            #expect(model.presentation.title == "Low Tide")
            #expect(model.presentation.duration == nil)
            #expect(model.controls.showStop)
        case .party:
            let party = try #require(state.partyDashboard)
            #expect(party.qrContent != nil)
            #expect(party.playback?.presentation.kind == .playing)
        case .partyNoGuests:
            let party = try #require(state.partyDashboard)
            #expect(party.qrContent == nil)
            #expect(party.playback?.presentation.kind == .playing)
        case .quizLobby:
            #expect(state.musicQuiz?.phase == .lobby)
            #expect(state.musicQuiz?.autoStartAt != nil)
        case .quizAnswering:
            #expect(state.musicQuiz?.phase == .answering)
            #expect(state.musicQuiz?.currentRound?.suggestions?.count == 4)
        case .quizReveal:
            #expect(state.musicQuiz?.phase == .reveal)
            #expect(state.musicQuiz?.currentRound?.correctSuggestionId == "s2")
            #expect(state.musicQuiz?.currentRound?.imageUrl != nil)
        case .quizFinished:
            #expect(state.musicQuiz?.phase == .finished)
            #expect(state.musicQuiz?.winners.map(\.name) == ["Alice"])
        case .quizWaiting:
            #expect(state.musicQuiz?.phase == .unknown)
        }
    }

    @Test("showing a scene puts the app in its phase with its models", arguments: GalleryScene.allCases)
    func sceneShows(scene: GalleryScene) throws {
        let state = try scene.makeState(now: now)
        let appState = makeAppState()
        appState.showGallery(state)
        #expect(appState.phase == state.phase)
        #expect(appState.activeServerOrigin == state.serverOrigin)
        #expect(appState.nowPlaying === state.nowPlaying)
        #expect(appState.playerPicker === state.playerPicker)
        #expect(appState.partyDashboard === state.partyDashboard)
        #expect(appState.musicQuiz === state.musicQuiz)
        #expect(appState.discovery.servers == state.discoveredServers)
        #expect(appState.pendingServer == state.pendingServer)
        #expect(appState.canControlPlayers == state.canControlPlayers)
    }

    @Test("only the transport and picker scenes preset a Now Playing overlay")
    func overlays() {
        let preset = GalleryScene.allCases.filter { $0.nowPlayingOverlay != .none }
        #expect(preset == [.nowPlayingTransport, .nowPlayingPicker])
    }

    @Test("a cover is deterministic per seed and differs between seeds")
    func coverDeterminism() {
        let first = GalleryCover.jpegData(seed: "/imageproxy/a", side: 160)
        #expect(first == GalleryCover.jpegData(seed: "/imageproxy/a", side: 160))
        #expect(first != GalleryCover.jpegData(seed: "/imageproxy/b", side: 160))
        #expect(GalleryCover.image(seed: "/imageproxy/a", side: 1024).size.width == 1024)
    }
}
