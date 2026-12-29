#if DEBUG
import Foundation
import MusicAssistantKit

/// The app state a gallery scene starts in, shown without any network.
struct GalleryState {
    var phase: AppPhase
    var serverOrigin: URL? = GalleryFixtures.origin
    var configuredServer: ConfiguredServer? = GalleryFixtures.configuredServer
    var discoveredServers: [DiscoveredServer] = []
    var pendingServer: ServerInfo?
    var deviceSignIn: DeviceSignIn?
    var setupError: String?
    var nowPlaying: NowPlayingModel?
    var playerPicker: PlayerPickerModel?
    var partyDashboard: PartyDashboardModel?
    var musicQuiz: MusicQuizDashboardModel?
    var home: HomeModel?
    var canControlPlayers = true
}

/// Developer screen gallery: `--gallery <scene>` starts the app in one of these
/// scenes with canned data, `--gallery-list` prints the scene names and exits.
/// DEBUG builds only.
enum GalleryScene: String, CaseIterable, Sendable {
    case setupServers = "setup-servers"
    case setupSignInCode = "setup-sign-in-code"
    case setupSignInCodeDenied = "setup-sign-in-code-denied"
    case setupSignIn = "setup-sign-in"
    case home
    case homeThisDevice = "home-this-device"
    case homeOnePlayer = "home-one-player"
    case homeManyPlayers = "home-many-players"
    case homeNoPlayers = "home-no-players"
    case homeNoTiles = "home-no-tiles"
    case homeGuest = "home-guest"
    case homeConnecting = "home-connecting"
    case homeReconnecting = "home-reconnecting"
    case homeUnreachable = "home-unreachable"
    case homeSignInFailed = "home-sign-in-failed"
    case search
    case searchNotThisDevice = "search-not-this-device"
    case searchSearching = "search-searching"
    case searchResults = "search-results"
    case searchStarting = "search-starting"
    case searchCannotPlay = "search-cannot-play"
    case searchNothingFound = "search-nothing-found"
    case searchFailed = "search-failed"
    case searchNoPlayers = "search-no-players"
    case searchPlayers = "search-players"
    case settings
    case settingsSignOut = "settings-sign-out"
    case privacyPolicy = "privacy-policy"
    case connecting
    case reconnecting
    case error
    case unsupported
    case unsupportedSavedServer = "unsupported-saved-server"
    case nowPlaying = "now-playing"
    case nowPlayingPaused = "now-playing-paused"
    case nowPlayingStopped = "now-playing-stopped"
    case nowPlayingNothing = "now-playing-nothing"
    case nowPlayingRadio = "now-playing-radio"
    case nowPlayingRadioSong = "now-playing-radio-song"
    case nowPlayingRadioStopped = "now-playing-radio-stopped"
    case nowPlayingExternal = "now-playing-external"
    case nowPlayingLongTitle = "now-playing-long-title"
    case nowPlayingTransport = "now-playing-transport"
    case nowPlayingPicker = "now-playing-picker"
    case nowPlayingPickerThisDevice = "now-playing-picker-this-device"
    case nowPlayingGuest = "now-playing-guest"
    case party
    case partyNoGuests = "party-no-guests"
    case partyPaused = "party-paused"
    case partyEmpty = "party-empty"
    case partyNoAccess = "party-no-access"
    case partyLongTitles = "party-long-titles"
    case partySwapped = "party-swapped"
    case partyKaraoke = "party-karaoke"
    case partyKaraokeIntro = "party-karaoke-intro"
    case partyKaraokeNoLyrics = "party-karaoke-no-lyrics"
    case partyKaraokeNoGuests = "party-karaoke-no-guests"
    case quizWaiting = "quiz-waiting"
    case quizPreparing = "quiz-preparing"
    case quizLobby = "quiz-lobby"
    case quizLobbyTwo = "quiz-lobby-2"
    case quizLobbyTwelve = "quiz-lobby-12"
    case quizLobbyThirty = "quiz-lobby-30"
    case quizLobbyHundred = "quiz-lobby-100"
    case quizAnswering = "quiz-answering"
    case quizAnsweringSixOptions = "quiz-answering-6-options"
    case quizAnsweringNineOptions = "quiz-answering-9-options"
    case quizAnsweringTwelveOptions = "quiz-answering-12-options"
    case quizReveal = "quiz-reveal"
    case quizRevealTwo = "quiz-reveal-2"
    case quizRevealTwelve = "quiz-reveal-12"
    case quizRevealThirty = "quiz-reveal-30"
    case quizRevealHundred = "quiz-reveal-100"
    case quizRevealSixOptions = "quiz-reveal-6-options"
    case quizRevealNineOptions = "quiz-reveal-9-options"
    case quizRevealTwelveOptions = "quiz-reveal-12-options"
    case quizTriviaAnswering = "quiz-trivia-answering"
    case quizTriviaAnsweringSixOptions = "quiz-trivia-answering-6-options"
    case quizTriviaAnsweringNineOptions = "quiz-trivia-answering-9-options"
    case quizTriviaAnsweringTwelveOptions = "quiz-trivia-answering-12-options"
    case quizTriviaReveal = "quiz-trivia-reveal"
    case quizTriviaRevealSixOptions = "quiz-trivia-reveal-6-options"
    case quizTriviaRevealNineOptions = "quiz-trivia-reveal-9-options"
    case quizTriviaRevealTwelveOptions = "quiz-trivia-reveal-12-options"
    case quizTimelineAnswering = "quiz-timeline-answering"
    case quizTimelineReveal = "quiz-timeline-reveal"
    case quizTimelineAnsweringLong = "quiz-timeline-answering-long"
    case quizTimelineRevealLong = "quiz-timeline-reveal-long"
    case quizTitleRevealAnswering = "quiz-title-reveal-answering"
    case quizTitleRevealReveal = "quiz-title-reveal-reveal"
    case quizGenericAnswering = "quiz-generic-answering"
    case quizGenericReveal = "quiz-generic-reveal"
    case quizFinished = "quiz-finished"
    case quizFinishedTwo = "quiz-finished-2"
    case quizFinishedTwelve = "quiz-finished-12"
    case quizFinishedThirty = "quiz-finished-30"
    case quizFinishedHundred = "quiz-finished-100"
    case quizFinishedNoWinner = "quiz-finished-no-winner"

    /// The scene requested on the command line, if any.
    static let launched: GalleryScene? = requestedName(
        in: ProcessInfo.processInfo.arguments
    ).flatMap(GalleryScene.init(rawValue:))

    /// The overlay Now Playing starts with in this scene.
    var nowPlayingOverlay: NowPlayingInteraction.Overlay {
        switch self {
        case .nowPlayingTransport: .transport
        case .nowPlayingPicker, .nowPlayingPickerThisDevice: .picker
        default: .none
        }
    }

    /// The screens pushed on top of home in this scene.
    var homeRoutes: [HomeRoute] {
        switch self {
        case .search, .searchNotThisDevice, .searchSearching, .searchResults, .searchStarting,
            .searchCannotPlay, .searchNothingFound, .searchFailed, .searchNoPlayers,
            .searchPlayers:
            [.search]
        case .settings, .settingsSignOut: [.settings]
        case .privacyPolicy: [.settings, .privacyPolicy]
        default: []
        }
    }

    /// Handle the gallery launch arguments: print the scene list and exit, or
    /// build the requested scene's state anchored at `now`. Exits with an error
    /// for an unknown scene or one that fails to build; nil without `--gallery`.
    @MainActor
    static func launchState(
        arguments: [String] = ProcessInfo.processInfo.arguments, now: Date = Date()
    ) -> GalleryState? {
        if arguments.contains("--gallery-list") {
            print(allCases.map(\.rawValue).joined(separator: "\n"))
            exit(0)
        }
        guard arguments.contains("--gallery") else { return nil }
        guard let name = requestedName(in: arguments), let scene = GalleryScene(rawValue: name)
        else {
            fail("unknown gallery scene; run with --gallery-list for the names")
        }
        do {
            return try scene.makeState(now: now)
        } catch {
            fail("gallery scene \(name) failed to build: \(error)")
        }
    }

    /// Build this scene's state; progress and countdowns are anchored at `now`.
    @MainActor
    func makeState(now: Date) throws -> GalleryState {
        typealias F = GalleryFixtures
        switch self {
        case .setupServers:
            let records = [
                [
                    "server_id": "3aeb2810c1b34a52", "name": "Music Assistant",
                    "internal_url": "http://192.0.2.10:8095",
                ],
                [
                    "server_id": "9f41c07d2e8a6b13", "name": "Studio",
                    "base_url": "http://192.0.2.24:8095",
                ],
            ]
            let servers = records.compactMap(DiscoveryParsing.candidate(fromTXT:))
            guard servers.count == records.count else { throw GalleryError.fixture("discovery") }
            return GalleryState(phase: .setup, configuredServer: nil, discoveredServers: servers)
        case .setupSignInCode, .setupSignInCodeDenied:
            return GalleryState(
                phase: .setup, configuredServer: nil,
                pendingServer: try F.decode(ServerInfo.self, from: WireFixtures.serverInfoJSON),
                deviceSignIn: DeviceSignIn(
                    deviceCode: "gallery", userCode: "RB4CSU66",
                    verificationURL: "\(F.origin.absoluteString)/?user_code=RB4CSU66", interval: 2
                ),
                setupError: self == .setupSignInCodeDenied ? "This sign-in was denied." : nil
            )
        case .setupSignIn:
            return GalleryState(
                phase: .setup, configuredServer: nil,
                pendingServer: try F.decode(ServerInfo.self, from: WireFixtures.serverInfoJSON)
            )
        case .home, .settings, .settingsSignOut, .privacyPolicy:
            return try homeState()
        case .homeThisDevice:
            return try homeState(deviceAddresses: F.livingRoomAddresses)
        case .homeOnePlayer:
            let player = F.player(
                id: "living-room", name: "Living Room", state: "playing", media: F.glassHorizon
            )
            let queue = try F.queue(
                id: "living-room", state: "playing",
                current: F.queueItem(F.glassHorizon, queueId: "living-room", index: 3), elapsed: 83
            )
            return try homeState(players: [player], queues: [queue])
        case .homeManyPlayers:
            let tracks = [F.glassHorizon, F.copperCoast, F.neonTides, F.velvetStatic, F.sunsetParade]
            let names = [
                "Attic", "Basement Workshop Speakers", "Bathroom", "Bedroom",
                "Children’s Playroom Ceiling Speakers (Upstairs)", "Dining Room", "Garage",
                "Garden Pavilion Outdoor Speakers", "Guest Room", "Hallway", "Kitchen",
                "Living Room", "Office", "Patio", "Study",
            ]
            var players: [[String: Any]] = []
            var queues: [String] = []
            for (index, name) in names.enumerated() {
                let id = "player-\(index)"
                let state = ["playing", "paused", "idle"][index % 3]
                // One player plays without saying what, like a soundbar on its TV input.
                let hasMedia = state != "idle" && name != "Bedroom"
                let track = tracks[index % tracks.count]
                players.append(
                    F.player(id: id, name: name, state: state, media: hasMedia ? track : nil)
                )
                if hasMedia {
                    queues.append(
                        try F.queue(
                            id: id, state: state,
                            current: F.queueItem(track, queueId: id, index: 0), elapsed: 30
                        )
                    )
                }
            }
            return try homeState(players: players, queues: queues)
        case .homeNoPlayers:
            return try homeState(players: [])
        case .homeNoTiles:
            return try homeState(features: [])
        case .homeGuest:
            var state = try homeState()
            state.canControlPlayers = false
            return state
        case .homeConnecting:
            return try homeState(connection: .connecting)
        case .homeReconnecting:
            return try homeState(connection: .reconnecting)
        case .homeUnreachable:
            return try homeState(connection: .unreachable)
        case .homeSignInFailed:
            return try homeState(connection: .signInFailed)
        case .search, .searchSearching, .searchResults, .searchStarting, .searchCannotPlay,
            .searchNothingFound, .searchFailed:
            return try searchState(home: homeState(deviceAddresses: F.livingRoomAddresses))
        case .searchNotThisDevice, .searchPlayers:
            return try searchState(home: homeState())
        case .searchNoPlayers:
            return try searchState(home: homeState(players: []))
        case .connecting:
            return GalleryState(phase: .connecting)
        case .reconnecting:
            var state = try nowPlayingState(now: now)
            state.phase = .reconnecting
            return state
        case .error:
            return GalleryState(phase: .error(message: "Could not reach the Music Assistant server"))
        case .unsupported, .unsupportedSavedServer:
            return GalleryState(
                phase: .unsupported(
                    reason: "The Music Assistant server is too old for this app; please update it",
                    savedServer: self == .unsupportedSavedServer
                )
            )
        case .nowPlaying, .nowPlayingTransport, .nowPlayingPicker:
            return try nowPlayingState(now: now)
        case .nowPlayingPickerThisDevice:
            return try nowPlayingState(now: now, deviceAddresses: F.livingRoomAddresses)
        case .nowPlayingGuest:
            var state = try nowPlayingState(now: now)
            state.canControlPlayers = false
            return state
        case .nowPlayingPaused:
            return try nowPlayingState(
                now: now, track: F.copperCoast, next: F.neonTides, state: "paused", elapsed: 167
            )
        case .nowPlayingStopped:
            var player = F.player(
                id: "living-room", name: "Living Room", state: "idle", media: F.glassHorizon
            )
            player["source_list"] = [F.queueSource(id: "living-room")]
            let queue = try F.queue(
                id: "living-room", state: "idle",
                current: F.queueItem(F.glassHorizon, queueId: "living-room", index: 3),
                next: F.queueItem(F.paperSatellites, queueId: "living-room", index: 4),
                elapsed: 83
            )
            return try nowPlayingState(now: now, players: [player], queues: [queue])
        case .nowPlayingNothing:
            let player = F.player(id: "living-room", name: "Living Room", state: "idle")
            let queue = try F.queue(
                id: "living-room", state: "idle", current: nil, items: 0, currentIndex: 0
            )
            return try nowPlayingState(now: now, players: [player], queues: [queue])
        case .nowPlayingRadio, .nowPlayingRadioSong, .nowPlayingRadioStopped:
            let radio = F.harborFM
            let reportsSong = self == .nowPlayingRadioSong
            let state = self == .nowPlayingRadioStopped ? "idle" : "playing"
            // The server reports the stream's song, with the station as its album.
            let onAir = F.Track(
                id: radio.id, title: "Low Tide", artists: ["Selma Rhodes"], album: radio.title,
                duration: reportsSong ? 214 : nil, mediaType: radio.mediaType,
                palette: radio.palette
            )
            let item = F.queueItem(
                radio, queueId: "living-room", index: 0, streamTitle: onAir.title,
                streamArtist: onAir.artistLine
            )
            var player = F.player(
                id: "living-room", name: "Living Room", state: state, media: onAir
            )
            if self == .nowPlayingRadioStopped {
                player["source_list"] = [F.queueSource(id: "living-room")]
            }
            if reportsSong, var current = player["current_media"] as? [String: Any] {
                current["elapsed_time"] = 96
                current["elapsed_time_last_updated"] = now.timeIntervalSince1970
                player["current_media"] = current
            }
            let queue = try F.queue(
                id: "living-room", state: state, current: item, elapsed: 1_312, items: 1,
                currentIndex: 0
            )
            return try nowPlayingState(now: now, players: [player], queues: [queue])
        case .nowPlayingExternal:
            let player = F.externalSourcePlayer(
                id: "living-room", name: "Living Room", media: F.velvetStatic, elapsed: 64,
                now: now
            )
            let queue = try F.queue(
                id: "living-room", state: "idle",
                current: F.queueItem(F.glassHorizon, queueId: "living-room", index: 3),
                active: false
            )
            return try nowPlayingState(now: now, players: [player], queues: [queue])
        case .nowPlayingLongTitle:
            return try nowPlayingState(
                now: now, track: F.longDrive, next: F.longDrive, elapsed: 312
            )
        case .party, .partyNoGuests, .partyPaused, .partyEmpty, .partyNoAccess,
            .partyLongTitles, .partySwapped, .partyKaraoke, .partyKaraokeIntro,
            .partyKaraokeNoLyrics, .partyKaraokeNoGuests:
            return try partyState(now: now)
        case .quizWaiting, .quizPreparing, .quizLobby, .quizLobbyTwo, .quizLobbyTwelve,
            .quizLobbyThirty, .quizLobbyHundred, .quizAnswering, .quizAnsweringSixOptions,
            .quizAnsweringNineOptions, .quizAnsweringTwelveOptions, .quizReveal, .quizRevealTwo,
            .quizRevealTwelve, .quizRevealThirty, .quizRevealHundred, .quizRevealSixOptions,
            .quizRevealNineOptions, .quizRevealTwelveOptions, .quizTriviaAnswering,
            .quizTriviaAnsweringSixOptions, .quizTriviaAnsweringNineOptions,
            .quizTriviaAnsweringTwelveOptions, .quizTriviaReveal, .quizTriviaRevealSixOptions,
            .quizTriviaRevealNineOptions, .quizTriviaRevealTwelveOptions, .quizTimelineAnswering,
            .quizTimelineReveal, .quizTimelineAnsweringLong, .quizTimelineRevealLong,
            .quizTitleRevealAnswering, .quizTitleRevealReveal, .quizGenericAnswering,
            .quizGenericReveal, .quizFinished, .quizFinishedTwo, .quizFinishedTwelve,
            .quizFinishedThirty, .quizFinishedHundred, .quizFinishedNoWinner:
            let model = MusicQuizDashboardModel()
            model.applyInitialState(try quizState(now: now))
            return GalleryState(phase: .showingDashboard(.musicQuiz), musicQuiz: model)
        }
    }

    // MARK: - Private

    private enum GalleryError: Error {
        case fixture(String)
    }

    private static func requestedName(in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "--gallery"),
            arguments.indices.contains(index + 1)
        else { return nil }
        return arguments[index + 1]
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("error: \(message)\n".utf8))
        exit(1)
    }

    /// Now Playing on "Living Room", with the player picker filled from the
    /// same snapshot as the live session does.
    @MainActor
    private func nowPlayingState(
        now: Date,
        track: GalleryFixtures.Track = GalleryFixtures.glassHorizon,
        next: GalleryFixtures.Track = GalleryFixtures.paperSatellites,
        state: String = "playing",
        elapsed: Double = 83,
        deviceAddresses: Set<RoutableIPAddress> = []
    ) throws -> GalleryState {
        typealias F = GalleryFixtures
        let player = F.player(
            id: "living-room", name: "Living Room", state: state, media: track,
            address: F.livingRoomAddress
        )
        let queue = try F.queue(
            id: "living-room", state: state,
            current: F.queueItem(track, queueId: "living-room", index: 3),
            next: F.queueItem(next, queueId: "living-room", index: 4), elapsed: elapsed
        )
        return try nowPlayingState(
            now: now, players: [player], queues: [queue], deviceAddresses: deviceAddresses
        )
    }

    /// Now Playing for the "living-room" player in a snapshot that also holds
    /// the other players of the house, for the picker. `deviceAddresses` are
    /// those of the Apple TV the app runs on.
    @MainActor
    private func nowPlayingState(
        now: Date, players: [[String: Any]], queues: [String],
        deviceAddresses: Set<RoutableIPAddress> = []
    ) throws -> GalleryState {
        typealias F = GalleryFixtures
        let snapshot = try F.snapshot(
            players: players + F.otherPlayers, queues: queues + (try F.otherQueues())
        )
        let picker = PlayerPickerModel()
        picker.applySnapshot(
            players: snapshot.players, queues: snapshot.queues, deviceAddresses: deviceAddresses
        )
        let model = NowPlayingModel(playerId: "living-room")
        model.applySnapshot(players: snapshot.players, queues: snapshot.queues, now: now)
        return GalleryState(
            phase: .showingDashboard(.nowPlaying), nowPlaying: model, playerPicker: picker
        )
    }

    /// Home on the imaginary server with the given features and connection
    /// state. Without `players` it shows the whole house: "Living Room" playing
    /// plus the other players. `deviceAddresses` are those of the Apple TV
    /// the app runs on.
    @MainActor
    private func homeState(
        players: [[String: Any]]? = nil,
        queues: [String] = [],
        features: [String] = ["party", "music_quiz"],
        connection: HomeModel.Connection = .connected,
        deviceAddresses: Set<RoutableIPAddress> = []
    ) throws -> GalleryState {
        typealias F = GalleryFixtures
        let home = HomeModel()
        home.path = homeRoutes
        if connection != .connecting {
            let snapshot: (players: [Player], queues: [PlayerQueue])
            if let players {
                snapshot = try F.snapshot(players: players, queues: queues)
            } else {
                let livingRoom = F.player(
                    id: "living-room", name: "Living Room", state: "playing", media: F.glassHorizon,
                    address: F.livingRoomAddress
                )
                let livingRoomQueue = try F.queue(
                    id: "living-room", state: "playing",
                    current: F.queueItem(F.glassHorizon, queueId: "living-room", index: 3),
                    elapsed: 83
                )
                snapshot = try F.snapshot(
                    players: [livingRoom] + F.otherPlayers,
                    queues: [livingRoomQueue] + (try F.otherQueues())
                )
            }
            home.players.applySnapshot(
                players: snapshot.players, queues: snapshot.queues,
                deviceAddresses: deviceAddresses
            )
            home.applyProviders(features.map { ProviderInstance(domain: $0) })
            let auth = AuthOutcome(
                mode: .durable, token: "gallery",
                user: MAUser(username: "alex", role: "user", displayName: "Alex")
            )
            let info = try F.decode(ServerInfo.self, from: WireFixtures.serverInfoJSON)
            home.apply(.connected(serverInfo: info, auth: auth))
        }
        switch connection {
        case .reconnecting:
            home.apply(.reconnecting(attempt: 0, delay: 1))
        case .unreachable:
            home.apply(.reconnecting(attempt: HomeModel.unreachableAfterAttempts - 1, delay: 4))
        case .signInFailed:
            home.apply(.stopped(.authFailed("no credentials available for this server")))
        case .connecting, .connected:
            break
        }
        return GalleryState(phase: .home, playerPicker: home.players, home: home)
    }
}
#endif
