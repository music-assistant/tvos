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
    var nowPlaying: NowPlayingModel?
    var playerPicker: PlayerPickerModel?
    var partyDashboard: PartyDashboardModel?
    var musicQuiz: MusicQuizDashboardModel?
    var canControlPlayers = true
}

/// Developer screen gallery: `--gallery <scene>` starts the app in one of these
/// scenes with canned data, `--gallery-list` prints the scene names and exits.
/// DEBUG builds only.
enum GalleryScene: String, CaseIterable, Sendable {
    case setupServers = "setup-servers"
    case setupSignIn = "setup-sign-in"
    case idle
    case connecting
    case reconnecting
    case error
    case unsupported
    case nowPlaying = "now-playing"
    case nowPlayingPaused = "now-playing-paused"
    case nowPlayingNothing = "now-playing-nothing"
    case nowPlayingRadio = "now-playing-radio"
    case nowPlayingLongTitle = "now-playing-long-title"
    case nowPlayingTransport = "now-playing-transport"
    case nowPlayingPicker = "now-playing-picker"
    case nowPlayingGuest = "now-playing-guest"
    case party
    case partyNoGuests = "party-no-guests"
    case quizLobby = "quiz-lobby"
    case quizAnswering = "quiz-answering"
    case quizReveal = "quiz-reveal"
    case quizFinished = "quiz-finished"
    case quizWaiting = "quiz-waiting"

    /// The scene requested on the command line, if any.
    static let launched: GalleryScene? = requestedName(
        in: ProcessInfo.processInfo.arguments
    ).flatMap(GalleryScene.init(rawValue:))

    /// The overlay Now Playing starts with in this scene.
    var nowPlayingOverlay: NowPlayingInteraction.Overlay {
        switch self {
        case .nowPlayingTransport: .transport
        case .nowPlayingPicker: .picker
        default: .none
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
                    "internal_url": "http://192.168.1.10:8095",
                ],
                [
                    "server_id": "9f41c07d2e8a6b13", "name": "Studio",
                    "base_url": "http://192.168.1.24:8095",
                ],
            ]
            let servers = records.compactMap(DiscoveryParsing.candidate(fromTXT:))
            guard servers.count == records.count else { throw GalleryError.fixture("discovery") }
            return GalleryState(phase: .setup, configuredServer: nil, discoveredServers: servers)
        case .setupSignIn:
            return GalleryState(
                phase: .setup, configuredServer: nil,
                pendingServer: try F.decode(ServerInfo.self, from: WireFixtures.serverInfoJSON)
            )
        case .idle:
            return GalleryState(phase: .idle, serverOrigin: nil)
        case .connecting:
            return GalleryState(phase: .connecting)
        case .reconnecting:
            var state = try nowPlayingState(now: now)
            state.phase = .reconnecting
            return state
        case .error:
            return GalleryState(phase: .error(message: "Could not reach the Music Assistant server"))
        case .unsupported:
            return GalleryState(
                phase: .unsupported(
                    reason: "The Music Assistant server is too old for this app; please update it"
                )
            )
        case .nowPlaying, .nowPlayingTransport, .nowPlayingPicker:
            return try nowPlayingState(now: now)
        case .nowPlayingGuest:
            var state = try nowPlayingState(now: now)
            state.canControlPlayers = false
            return state
        case .nowPlayingPaused:
            return try nowPlayingState(
                now: now, track: F.copperCoast, next: F.neonTides, state: "paused", elapsed: 167
            )
        case .nowPlayingNothing:
            let player = F.player(id: "living-room", name: "Living Room", state: "idle")
            let queue = try F.queue(
                id: "living-room", state: "idle", current: nil, items: 0, currentIndex: 0
            )
            return try nowPlayingState(now: now, players: [player], queues: [queue])
        case .nowPlayingRadio:
            let radio = F.harborFM
            let item = F.queueItem(
                radio, queueId: "living-room", index: 0, streamTitle: "Low Tide",
                streamArtist: "Selma Rhodes"
            )
            let player = F.player(
                id: "living-room", name: "Living Room", state: "playing", media: radio
            )
            let queue = try F.queue(
                id: "living-room", state: "playing", current: item, elapsed: 1_312, items: 1,
                currentIndex: 0
            )
            return try nowPlayingState(now: now, players: [player], queues: [queue])
        case .nowPlayingLongTitle:
            return try nowPlayingState(
                now: now, track: F.longDrive, next: F.longDrive, elapsed: 312
            )
        case .party, .partyNoGuests:
            let party = PartyDashboardModel()
            let config = try F.decode(
                PartyConfig.self, from: WireFixtures.partyConfigJSON(partyName: "Rooftop Party")
            )
            let joinURL =
                self == .party ? "http://192.168.1.10:8095/?dashboard=JOIN42&path=%2Fparty" : nil
            party.applyConfig(config, joinURL: joinURL)
            let track = self == .party ? F.sunsetParade : F.velvetStatic
            let snapshot = try F.snapshot(
                players: [F.player(id: "patio", name: "Patio", state: "playing", media: track)],
                queues: [
                    try F.queue(
                        id: "patio", state: "playing",
                        current: F.queueItem(track, queueId: "patio", index: 5),
                        next: F.queueItem(F.paperSatellites, queueId: "patio", index: 6),
                        elapsed: 61
                    )
                ]
            )
            party.bindPlayback(playerId: "patio")
                .applySnapshot(players: snapshot.players, queues: snapshot.queues, now: now)
            return GalleryState(phase: .showingDashboard(.party), partyDashboard: party)
        case .quizLobby:
            let players = ["Alice", "Bob", "Charlie", "Dana", "Eve"].map {
                F.quizPlayer($0, score: 0)
            }
            return quizState(
                try F.quizState(phase: "lobby", now: now, players: players, autoStartIn: 25)
            )
        case .quizAnswering:
            let players = [
                F.quizPlayer("Alice", score: 30, answered: true),
                F.quizPlayer("Bob", score: 20, answered: false),
                F.quizPlayer("Charlie", score: 20, answered: true),
                F.quizPlayer("Dana", score: 10, answered: false),
                F.quizPlayer("Eve", score: 0, answered: true),
            ]
            let round = F.quizRound(now: now, deadlineIn: 18, revealed: false)
            return quizState(
                try F.quizState(phase: "answering", now: now, players: players, round: round)
            )
        case .quizReveal:
            let players = [
                F.quizPlayer("Alice", score: 40, answered: true, points: 10),
                F.quizPlayer("Bob", score: 20, answered: true, points: 0),
                F.quizPlayer("Charlie", score: 30, answered: true, points: 10),
                F.quizPlayer("Dana", score: 10, answered: true, points: 0),
                F.quizPlayer("Eve", score: 10, answered: true, points: 10),
            ]
            let round = F.quizRound(now: now, deadlineIn: -2, revealed: true, autoAdvanceIn: 9)
            return quizState(
                try F.quizState(phase: "reveal", now: now, players: players, round: round)
            )
        case .quizFinished:
            let players = [
                F.quizPlayer("Alice", score: 70), F.quizPlayer("Bob", score: 40),
                F.quizPlayer("Charlie", score: 60), F.quizPlayer("Dana", score: 30),
                F.quizPlayer("Eve", score: 20), F.quizPlayer("Frank", score: 10),
            ]
            let round = F.quizRound(now: now, deadlineIn: -20, revealed: true)
            return quizState(
                try F.quizState(phase: "finished", now: now, players: players, round: round)
            )
        case .quizWaiting:
            return quizState(nil)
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
        elapsed: Double = 83
    ) throws -> GalleryState {
        typealias F = GalleryFixtures
        let player = F.player(id: "living-room", name: "Living Room", state: state, media: track)
        let queue = try F.queue(
            id: "living-room", state: state,
            current: F.queueItem(track, queueId: "living-room", index: 3),
            next: F.queueItem(next, queueId: "living-room", index: 4), elapsed: elapsed
        )
        return try nowPlayingState(now: now, players: [player], queues: [queue])
    }

    /// Now Playing for the "living-room" player in a snapshot that also holds
    /// the other players of the house, for the picker.
    @MainActor
    private func nowPlayingState(
        now: Date, players: [[String: Any]], queues: [String]
    ) throws -> GalleryState {
        typealias F = GalleryFixtures
        let others = [
            F.player(id: "kitchen", name: "Kitchen", state: "paused", media: F.copperCoast),
            F.player(id: "office", name: "Office", state: "idle"),
            F.player(id: "patio", name: "Patio", state: "playing", media: F.neonTides),
            F.player(id: "bedroom", name: "Bedroom", state: "idle"),
            F.player(id: "tv-display", name: "TV Display", state: "idle", type: "display"),
        ]
        let otherQueues = [
            try F.queue(
                id: "kitchen", state: "paused",
                current: F.queueItem(F.copperCoast, queueId: "kitchen", index: 0), elapsed: 40
            ),
            try F.queue(
                id: "patio", state: "playing",
                current: F.queueItem(F.neonTides, queueId: "patio", index: 2), elapsed: 12
            ),
        ]
        let snapshot = try F.snapshot(players: players + others, queues: queues + otherQueues)
        let picker = PlayerPickerModel()
        picker.applySnapshot(players: snapshot.players, queues: snapshot.queues)
        let model = NowPlayingModel(playerId: "living-room")
        model.applySnapshot(players: snapshot.players, queues: snapshot.queues, now: now)
        return GalleryState(
            phase: .showingDashboard(.nowPlaying), nowPlaying: model, playerPicker: picker
        )
    }

    @MainActor
    private func quizState(_ state: QuizState?) -> GalleryState {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(state)
        return GalleryState(phase: .showingDashboard(.musicQuiz), musicQuiz: model)
    }
}
#endif
