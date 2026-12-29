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
        case .setupSignInCode, .setupSignInCodeDenied:
            #expect(state.pendingServer != nil)
            #expect(state.deviceSignIn != nil)
            #expect((state.setupError != nil) == (scene == .setupSignInCodeDenied))
        case .setupSignIn:
            #expect(state.pendingServer != nil)
        case .home, .settings, .settingsSignOut, .privacyPolicy:
            let home = try #require(state.home)
            #expect(state.phase == .home)
            #expect(home.connection == .connected)
            #expect(home.userName == "Alex")
            #expect(home.hasParty && home.hasMusicQuiz)
            #expect(home.playerEntries.count == 5)
            #expect(home.preferredFocus == .player("living-room"))
            #expect(home.players.thisDevicePlayerId == nil)
            #expect(state.playerPicker === home.players)
            #expect(scene.homeRoutes.isEmpty == (scene == .home))
        case .homeThisDevice:
            let home = try #require(state.home)
            #expect(
                home.playerEntries.map(\.name)
                    == ["Living Room", "Bedroom", "Kitchen", "Office", "Patio"]
            )
            #expect(home.players.thisDevicePlayerId == "living-room")
        case .homeOnePlayer:
            #expect(state.home?.playerEntries.map(\.name) == ["Living Room"])
        case .homeManyPlayers:
            let entries = try #require(state.home?.playerEntries)
            #expect(entries.count == 15)
            #expect(Set(entries.map(\.playbackState)) == [.playing, .paused, .idle])
            #expect(entries.contains { $0.playbackState == .playing && $0.title == nil })
        case .homeNoPlayers:
            #expect(state.home?.players.hasSnapshot == true)
            #expect(state.home?.playerEntries.isEmpty == true)
        case .homeNoTiles:
            #expect(state.home?.hasParty == false)
            #expect(state.home?.hasMusicQuiz == false)
            #expect(state.home?.playerEntries.isEmpty == false)
        case .homeGuest:
            #expect(!state.canControlPlayers)
            #expect(state.home?.playerEntries.isEmpty == false)
        case .homeConnecting:
            #expect(state.home?.connection == .connecting)
            #expect(state.home?.players.hasSnapshot == false)
        case .homeReconnecting:
            #expect(state.home?.connection == .reconnecting)
            #expect(state.home?.playerEntries.isEmpty == false)
        case .homeUnreachable:
            #expect(state.home?.connection == .unreachable)
        case .homeSignInFailed:
            #expect(state.home?.connection == .signInFailed)
        case .search, .searchSearching, .searchNothingFound, .searchFailed, .searchNoPlayers:
            let expected: [GalleryScene: SearchModel.State] = [
                .searchSearching: .searching, .searchNothingFound: .nothingFound,
                .searchFailed: .failed,
            ]
            let search = try #require(state.home?.search)
            #expect(search.state == expected[scene] ?? .idle)
            #expect(search.text.isEmpty == (expected[scene] == nil))
            #expect(state.home?.playerEntries.isEmpty == (scene == .searchNoPlayers))
        case .searchResults, .searchNotThisDevice, .searchStarting, .searchCannotPlay,
            .searchPlayers:
            let home = try #require(state.home)
            guard case .results(let shelves) = home.search.state else {
                Issue.record("Expected results in \(scene)")
                return
            }
            #expect(shelves.map(\.kind) == SearchShelf.Kind.allCases)
            let tracks = shelves[0].items
            #expect(tracks.contains { $0.artworkURL(origin: GalleryFixtures.origin, size: 512) == nil })
            #expect(tracks.contains { $0.title.hasSuffix("(Live at the Harbor Hall)") })
            #expect(home.search.starting == (scene == .searchStarting ? tracks[0] : nil))
            #expect(home.search.failedToStart == (scene == .searchCannotPlay ? tracks[0] : nil))
            let player = home.searchPlayer(chosenId: nil)
            #expect(player?.playerId == "living-room")
            #expect(
                player?.isThisDevice
                    == (scene != .searchNotThisDevice && scene != .searchPlayers)
            )
        case .connecting, .error, .unsupported, .unsupportedSavedServer:
            #expect(state.nowPlaying == nil)
            #expect(state.home == nil)
        case .nowPlaying, .nowPlayingTransport, .nowPlayingPicker,
            .nowPlayingPickerThisDevice, .nowPlayingGuest, .reconnecting, .nowPlayingLongTitle:
            let model = try #require(state.nowPlaying)
            #expect(model.presentation.kind == .playing)
            #expect(model.presentation.playbackState == .playing)
            #expect(model.presentation.upNext != nil)
            #expect(model.artworkURL(origin: GalleryFixtures.origin) != nil)
            #expect(model.anchor?.elapsed(at: now) ?? 0 > 0)
            #expect(model.presentation.hasProgressBar)
            #expect(model.presentation.backdropColor != nil)
            let entries = try #require(
                state.playerPicker?.entries(selectedPlayerId: model.playerId)
            )
            #expect(entries.count == 5)
            #expect(
                entries.filter(\.isThisDevice).map(\.playerId)
                    == (scene == .nowPlayingPickerThisDevice ? ["living-room"] : [])
            )
            #expect(state.canControlPlayers == (scene != .nowPlayingGuest))
        case .nowPlayingPaused:
            #expect(state.nowPlaying?.presentation.playbackState == .paused)
            #expect(
                state.nowPlaying?.presentation.backdropColor
                    == RGBColor(red: 63, green: 127, blue: 114)
            )
        case .nowPlayingStopped:
            let model = try #require(state.nowPlaying)
            #expect(model.presentation.kind == .playing)
            #expect(model.presentation.playbackState == .idle)
            #expect(model.presentation.title == GalleryFixtures.glassHorizon.title)
            #expect(model.presentation.hasProgressBar)
            #expect(model.anchor?.elapsed(at: now.addingTimeInterval(60)) == 83)
            #expect(model.controls.centerControl(playbackState: .idle)?.action == .playPause)
        case .nowPlayingNothing:
            #expect(state.nowPlaying?.presentation.kind == .nothingPlaying)
        case .nowPlayingRadioStopped:
            let model = try #require(state.nowPlaying)
            #expect(model.presentation.kind == .playing)
            #expect(model.presentation.playbackState == .idle)
            #expect(model.presentation.title == "Low Tide")
            #expect(model.presentation.hidesPosition)
            #expect(!model.presentation.hasProgressBar)
            #expect(
                model.controls.centerControl(playbackState: .idle)
                    == .init(action: .playPause, isStop: false)
            )
        case .nowPlayingRadio:
            let model = try #require(state.nowPlaying)
            #expect(model.presentation.title == "Low Tide")
            #expect(model.presentation.backdropColor == RGBColor(red: 64, green: 127, blue: 115))
            #expect(model.presentation.artistLine == "Selma Rhodes")
            #expect(model.presentation.albumLine == GalleryFixtures.harborFM.title)
            #expect(model.presentation.duration == nil)
            #expect(!model.presentation.hasProgressBar)
            #expect(model.controls.showStop)
        case .nowPlayingRadioSong:
            let model = try #require(state.nowPlaying)
            #expect(model.presentation.title == "Low Tide")
            #expect(model.presentation.duration == 214)
            #expect(model.anchor?.elapsed(at: now) == 96)
            #expect(model.presentation.hasProgressBar)
            #expect(model.controls.showStop && !model.controls.canSeek)
        case .nowPlayingExternal:
            let model = try #require(state.nowPlaying)
            #expect(model.presentation.title == GalleryFixtures.velvetStatic.title)
            // The one Now Playing scene that keeps the blurred artwork background.
            #expect(model.presentation.backdropColor == nil)
            #expect(model.presentation.upNext == nil)
            #expect(model.anchor?.elapsed(at: now) == 64)
            #expect(model.artworkURL(origin: GalleryFixtures.origin) != nil)
            #expect(model.controls.canNext && !model.controls.canSeek)
        case .party, .partySwapped:
            let party = try #require(state.partyDashboard)
            #expect(party.qrContent != nil)
            #expect(party.playback?.presentation.kind == .playing)
            #expect(party.content == .queue)
            #expect(party.stack.count == 5)
            #expect(party.currentEntry?.skipVotes == 2)
            #expect(party.skipVotesRequired == 3)
            #expect(party.isSwapped(at: now) == (scene == .partySwapped))
        case .partyNoGuests:
            let party = try #require(state.partyDashboard)
            #expect(party.qrContent == nil)
            #expect(party.playback?.presentation.kind == .playing)
            #expect(party.stack.count == 5)
        case .partyPaused:
            let party = try #require(state.partyDashboard)
            #expect(party.playback?.presentation.playbackState == .paused)
            #expect(party.content == .queue)
        case .partyEmpty:
            #expect(state.partyDashboard?.content == .empty)
        case .partyNoAccess:
            #expect(state.partyDashboard?.content == .playerUnavailable)
        case .partyLongTitles:
            let party = try #require(state.partyDashboard)
            #expect(party.stack.count == 5)
            #expect(party.currentEntry?.item.mediaItem?.name == GalleryFixtures.longDrive.title)
        case .partyKaraoke, .partyKaraokeIntro, .partyKaraokeNoGuests:
            let party = try #require(state.partyDashboard)
            #expect(party.isKaraoke)
            #expect(party.stack.count == 2)
            #expect((party.qrContent == nil) == (scene == .partyKaraokeNoGuests))
            guard case .loaded(_, let lyrics?) = party.lyrics else {
                Issue.record("Expected lyrics in \(scene)")
                return
            }
            let elapsed = party.playback?.anchor?.elapsed(at: now) ?? 0
            #expect(lyrics.showsIntro(at: elapsed) == (scene == .partyKaraokeIntro))
        case .partyKaraokeNoLyrics:
            let party = try #require(state.partyDashboard)
            #expect(party.lyrics == .loaded(itemId: party.currentEntry?.id ?? "", nil))
        case .quizWaiting:
            #expect(state.musicQuiz?.screen == .waiting)
        case .quizPreparing:
            #expect(state.musicQuiz?.screen == .preparing)
        case .quizLobby, .quizLobbyTwo, .quizLobbyTwelve, .quizLobbyThirty, .quizLobbyHundred:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.screen == .lobby)
            #expect(quiz.joinURL != nil)
            let expected: [GalleryScene: Int] = [
                .quizLobby: 5, .quizLobbyTwo: 2, .quizLobbyTwelve: 12, .quizLobbyThirty: 30,
                .quizLobbyHundred: 100,
            ]
            #expect(quiz.lobbyPlayers.count == expected[scene])
            #expect((quiz.autoStartAt != nil) == (scene == .quizLobby))
        case .quizAnswering:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.screen == .answering)
            #expect(quiz.currentRound?.suggestions?.count == 4)
            #expect(quiz.progress.filter { $0.status == .done }.count == 3)
            #expect(quiz.lateJoinURL != nil)
        case .quizReveal, .quizRevealTwo, .quizRevealTwelve, .quizRevealThirty, .quizRevealHundred:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.screen == .reveal)
            #expect(quiz.currentRound?.correctSuggestionId == "s2")
            #expect(quiz.currentRound?.imageUrl != nil)
            #expect(quiz.currentRound?.fastest?.name == "Alice")
            #expect(quiz.standings.first?.roundPoints == 1000)
            #expect(quiz.pickers(of: "s2").contains("Alice"))
        case .quizAnsweringSixOptions, .quizAnsweringNineOptions, .quizAnsweringTwelveOptions,
            .quizRevealSixOptions, .quizRevealNineOptions, .quizRevealTwelveOptions,
            .quizTriviaAnsweringSixOptions, .quizTriviaAnsweringNineOptions,
            .quizTriviaAnsweringTwelveOptions, .quizTriviaRevealSixOptions,
            .quizTriviaRevealNineOptions, .quizTriviaRevealTwelveOptions:
            let quiz = try #require(state.musicQuiz)
            let suggestions = try #require(quiz.currentRound?.suggestions)
            #expect([6, 9, 12].contains(suggestions.count))
            #expect(scene.rawValue.hasSuffix("-\(suggestions.count)-options"))
            let trivia = scene.rawValue.hasPrefix("quiz-trivia")
            #expect(quiz.game == (trivia ? .trivia : .guessTheSong))
            #expect(quiz.screen == (scene.rawValue.contains("reveal") ? .reveal : .answering))
            if quiz.screen == .reveal {
                let correct = try #require(quiz.currentRound?.correctSuggestionId)
                let correctLabel = suggestions.first { $0.suggestionId == correct }?.label
                #expect(quiz.currentRound?.answerLabel == correctLabel)
                #expect(quiz.pickers(of: correct).contains("Alice"))
            }
        case .quizTriviaAnswering:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.game == .trivia)
            #expect(quiz.currentRound?.question != nil)
            #expect(quiz.progress.count == 12)
        case .quizTriviaReveal:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.game == .trivia)
            #expect(quiz.currentRound?.answerLabel == "The Quiet Hours")
            #expect(quiz.currentRound?.imageUrl == nil)
        case .quizTimelineAnswering:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.answerType == .timeline)
            #expect(quiz.currentRound?.timeline?.count == 4)
            #expect(quiz.progress.map(\.status).contains(.partial))
        case .quizTimelineReveal:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.currentRound?.revealedEntry?.releaseYear == 1997)
            #expect(quiz.standings.first { $0.name == "Alice" }?.roundPoints == 1250)
        case .quizTimelineAnsweringLong, .quizTimelineRevealLong:
            let quiz = try #require(state.musicQuiz)
            let timeline = try #require(quiz.currentRound?.timeline)
            #expect(timeline.count == 21)
            #expect(quiz.screen == (scene == .quizTimelineRevealLong ? .reveal : .answering))
            #expect(
                quiz.currentRound?.revealedEntry
                    == (scene == .quizTimelineRevealLong ? timeline[19] : nil)
            )
            if scene == .quizTimelineRevealLong {
                #expect(quiz.standings.first { $0.name == "Bob" }?.roundPoints == 1000)
            }
        case .quizTitleRevealAnswering:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.answerType == .hintText)
            #expect(quiz.currentRound?.mask?.contains(nil) == true)
            #expect(quiz.progress.prefix(2).map(\.name) == ["Charlie", "Alice"])
        case .quizTitleRevealReveal:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.currentRound?.mask?.contains(nil) == false)
            #expect(quiz.standings.first?.name == "Charlie")
        case .quizGenericAnswering, .quizGenericReveal:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.game == .other)
            #expect(quiz.answerType == .unknown)
            #expect(quiz.currentRound?.question != nil)
        case .quizFinished, .quizFinishedTwo, .quizFinishedTwelve, .quizFinishedThirty,
            .quizFinishedHundred:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.screen == .finished)
            #expect(quiz.winners.count == 1)
            #expect(quiz.awards.count == 4)
            #expect(quiz.isFinalRound)
        case .quizFinishedNoWinner:
            let quiz = try #require(state.musicQuiz)
            #expect(quiz.winners.isEmpty)
            #expect(quiz.awards.isEmpty)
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
        #expect(appState.home === state.home)
        #expect(appState.discovery.servers == state.discoveredServers)
        #expect(appState.pendingServer == state.pendingServer)
        #expect(appState.canControlPlayers == state.canControlPlayers)
    }

    @Test("only the transport and picker scenes preset a Now Playing overlay")
    func overlays() {
        let preset = GalleryScene.allCases.filter { $0.nowPlayingOverlay != .none }
        #expect(preset == [.nowPlayingTransport, .nowPlayingPicker, .nowPlayingPickerThisDevice])
    }

    @Test("only the search and settings scenes push screens on top of home")
    func homeRoutes() throws {
        for scene in GalleryScene.allCases {
            let expected: [HomeRoute]
            switch scene {
            case .settings, .settingsSignOut: expected = [.settings]
            case .privacyPolicy: expected = [.settings, .privacyPolicy]
            default: expected = scene.rawValue.hasPrefix("search") ? [.search] : []
            }
            #expect(try scene.makeState(now: now).home?.path ?? [] == expected)
        }
    }

    @Test("a cover is deterministic per seed and differs between seeds")
    func coverDeterminism() {
        let first = GalleryCover.jpegData(seed: "/imageproxy/a", side: 160)
        #expect(first == GalleryCover.jpegData(seed: "/imageproxy/a", side: 160))
        #expect(first != GalleryCover.jpegData(seed: "/imageproxy/b", side: 160))
        #expect(GalleryCover.image(seed: "/imageproxy/a", side: 1024).size.width == 1024)
    }
}
