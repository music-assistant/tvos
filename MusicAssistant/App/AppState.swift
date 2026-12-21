import Foundation
import MusicAssistantKit
import SwiftUI
import UIKit

/// Top-level presentation state of the app.
public enum AppPhase: Equatable {
    case setup
    case idle
    case connecting
    case showingDashboard(DashboardType)
    case reconnecting
    case error(message: String)
    case unsupported(reason: String)
}

/// Persisted (non-secret) configuration of the selected server.
public struct ConfiguredServer: Equatable, Sendable {
    public let serverId: String
    public let origin: URL
    public let name: String
}

/// Central state machine: routes launch intents, owns the dashboard session
/// (connection, auth, snapshot, events) and drives which screen is visible.
@MainActor
@Observable
final class AppState: DashboardRouterDelegate {
    public private(set) var phase: AppPhase = .setup

    // Setup flow state (SetupView bindings)
    public var setupBusy = false
    public var setupError: String?
    public private(set) var pendingServer: ServerInfo?
    public private(set) var pendingOrigin: URL?

    let router = DashboardRouter()
    let discovery = ServerDiscovery()
    #if DEBUG
    let artworkLoader = ArtworkLoader(protocolClasses: GalleryArtworkProtocol.protocolClasses)
    #else
    let artworkLoader = ArtworkLoader()
    #endif
    public private(set) var nowPlaying: NowPlayingModel?
    public private(set) var playerPicker: PlayerPickerModel?
    public private(set) var partyDashboard: PartyDashboardModel?
    public private(set) var musicQuiz: MusicQuizDashboardModel?
    /// Whether the session's user may control players. False for a guest viewer
    /// and until a session has signed in, so Now Playing then offers no transport
    /// controls.
    public private(set) var canControlPlayers = false
    private(set) var activeServerOrigin: URL?

    private let tokenStore: any TokenStore
    private let defaults: UserDefaults
    private let identityProbe: ServerIdentityProbe
    private var session: MASession?
    private var sessionTasks: [Task<Void, Never>] = []
    private var lastIntent: LaunchIntent?

    init(
        tokenStore: any TokenStore = KeychainTokenStore(),
        defaults: UserDefaults = .standard,
        identityProbe: ServerIdentityProbe = ServerIdentityProbe()
    ) {
        self.tokenStore = tokenStore
        self.defaults = defaults
        self.identityProbe = identityProbe
        self.router.delegate = self
        #if DEBUG
        if let galleryState = GalleryScene.launchState() {
            if let server = galleryState.configuredServer {
                overrideConfiguredServer(server)
            }
            showGallery(galleryState)
            return
        }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--uitest-reset") {
            clearConfiguredServer()
        }
        #endif
        phase = configuredServer == nil ? .setup : .idle
        #if DEBUG
        // Test hook: deliver a launch URI from the command line, bypassing the
        // system open-URL confirmation dialog in UI/simulator testing.
        if let index = arguments.firstIndex(of: "--uitest-open-url"),
            arguments.indices.contains(index + 1),
            let url = URL(string: arguments[index + 1])
        {
            Task { @MainActor [weak self] in
                self?.handleOpenURL(url)
            }
        }
        #endif
    }

    // MARK: - Launch URI handling (cold + warm)

    public func handleOpenURL(_ url: URL) {
        let result = LaunchIntentParser.parse(url)
        if case .show(let intent) = result {
            lastIntent = intent
        }
        router.handleParseResult(result)
    }

    // MARK: - DashboardRouterDelegate

    public func routerShowDashboard(_ intent: LaunchIntent, generation: UUID) {
        teardownSession()
        prepareDashboard(for: intent.type, playerId: intent.playerId)
        activeServerOrigin = intent.serverOrigin
        setPhase(.connecting)
        startDashboardSession(intent: intent, generation: generation)
    }

    public func routerAdoptSession(type: DashboardType, playerId: String?, generation: UUID) {
        guard let session else { return }
        if type == .nowPlaying, playerId == nil {
            routerEnterUnsupported(
                reason: "The \(type.rawValue) dashboard is not available yet"
            )
            return
        }
        // Adopt the new type/player in place on the existing authenticated
        // connection: discard the previous dashboard's state and re-snapshot.
        clearDashboardModels()
        prepareDashboard(for: type, playerId: playerId)
        setPhase(.showingDashboard(type))
        Task { [weak self] in
            await self?.runSnapshot(connection: session)
        }
    }

    public func routerHideDashboard() {
        teardownSession()
        setPhase(configuredServer == nil ? .setup : .idle)
    }

    public func routerEnterUnsupported(reason: String) {
        teardownSession()
        router.reset()
        setPhase(.unsupported(reason: reason))
    }

    // MARK: - Error/unsupported recovery

    public func retry() {
        if let lastIntent {
            router.reset()
            router.handleParseResult(.show(lastIntent))
        } else {
            dismissToIdle()
        }
    }

    public func dismissToIdle() {
        teardownSession()
        router.reset()
        setPhase(configuredServer == nil ? .setup : .idle)
    }

    // MARK: - Dashboard session

    private func startDashboardSession(intent: LaunchIntent, generation: UUID) {
        let origin = intent.serverOrigin
        let task = Task { [weak self] in
            guard let self else { return }
            let info: ServerInfo
            do {
                info = try await self.identityProbe.probe(origin: origin)
            } catch {
                guard self.router.generation == generation else { return }
                self.enterError(message: "Could not reach the Music Assistant server")
                return
            }
            guard self.router.generation == generation else { return }
            switch ServerCompatibility.check(info) {
            case .serverTooOld:
                self.routerEnterUnsupported(
                    reason: "The Music Assistant server is too old for this app; please update it"
                )
                return
            case .appTooOld:
                self.routerEnterUnsupported(
                    reason: "This app is too old for the Music Assistant server; please update it"
                )
                return
            case .compatible:
                break
            }
            self.launchSession(intent: intent, origin: origin)
        }
        sessionTasks.append(task)
    }

    private func launchSession(intent: LaunchIntent, origin: URL) {
        activeServerOrigin = origin
        // The dashboard's state source(s) were created up front in
        // `prepareDashboard`; the session only wires the connection to them.
        let authenticator = DashboardAuthenticator(
            tokenStore: tokenStore, viewerCode: intent.viewerCode
        )
        let session = MASession(
            origin: origin,
            authenticator: authenticator,
            snapshotHook: { [weak self] connection, _ in
                await self?.runSnapshot(connection: connection)
            }
        )
        self.session = session

        let statusTask = Task { [weak self] in
            for await status in await session.statuses() {
                self?.handleSessionStatus(status)
            }
        }
        let eventTask = Task { [weak self] in
            for await event in await session.events() {
                self?.handleSessionEvent(event)
            }
        }
        sessionTasks.append(contentsOf: [statusTask, eventTask])
        Task { await session.start() }
    }

    /// Runs after every (re)connect+auth, before events are delivered.
    private func runSnapshot(connection: any MACommandSending) async {
        await fetchDashboardSessions(connection: connection)
        if let model = nowPlaying {
            await fetchNowPlayingSnapshot(connection: connection, model: model)
        } else if let model = partyDashboard {
            await fetchPartySnapshot(connection: connection, model: model)
        } else if let model = musicQuiz {
            await fetchQuizSnapshot(connection: connection, model: model)
        }
    }

    /// Create the state source(s) for a dashboard type. All current dashboard
    /// types render natively; the switch is exhaustive so a future type is a
    /// compile-time reminder to handle it.
    private func prepareDashboard(for type: DashboardType, playerId: String?) {
        switch type {
        case .nowPlaying:
            nowPlaying = NowPlayingModel(playerId: playerId ?? "")
            if playerPicker == nil { playerPicker = PlayerPickerModel() }
        case .party:
            partyDashboard = PartyDashboardModel()
        case .musicQuiz:
            musicQuiz = MusicQuizDashboardModel()
        }
    }

    /// Drop the dashboard state sources without tearing down the connection
    /// (used when adopting a replacement dashboard in place). The player picker
    /// persists so a Now Playing → Now Playing adopt keeps its accumulated list.
    private func clearDashboardModels() {
        nowPlaying = nil
        partyDashboard = nil
        musicQuiz = nil
    }

    /// Fetch the Party dashboard's public state: configuration, join URL and the
    /// party queue's playback. Guarded by the model's identity so a snapshot for
    /// a replaced dashboard is discarded.
    private func fetchPartySnapshot(
        connection: any MACommandSending, model: PartyDashboardModel
    ) async {
        let client = PartyDashboardClient(connection: connection)
        do {
            let config = try await client.config()
            let joinURL = try await client.joinURL()
            let partyPlayerId = try await client.partyPlayerId()
            guard partyDashboard === model else { return }
            model.applyConfig(config, joinURL: joinURL)
            if let partyPlayerId, !partyPlayerId.isEmpty {
                let playback = model.bindPlayback(playerId: partyPlayerId)
                await fetchPartyPlayback(connection: connection, playback: playback, owner: model)
            }
        } catch {
            Log.dashboard.warning("Party snapshot fetch failed: \(error)")
        }
    }

    /// Snapshot the party queue's playback into its bound Now Playing model.
    private func fetchPartyPlayback(
        connection: any MACommandSending, playback: NowPlayingModel, owner: PartyDashboardModel
    ) async {
        do {
            let players = try await connection.request("players/all", as: [Player].self)
            let queues = try await connection.request("player_queues/all", as: [PlayerQueue].self)
            guard partyDashboard === owner, owner.playback === playback else { return }
            playback.applySnapshot(players: players, queues: queues, now: Date())
        } catch {
            Log.dashboard.warning("Party playback snapshot failed: \(error)")
        }
    }

    /// Fetch the Music Quiz public state (`music_quiz/public_state`) so the
    /// display renders the running game — round, options, players — before any
    /// event arrives. Any failure still establishes the baseline (keeping state
    /// carried over from an earlier connection) rather than blocking rendering.
    /// Guarded by the model's identity so a snapshot for a replaced dashboard is
    /// discarded.
    private func fetchQuizSnapshot(
        connection: any MACommandSending, model: MusicQuizDashboardModel
    ) async {
        let client = MusicQuizDashboardClient(connection: connection)
        do {
            let state = try await client.publicState()
            guard musicQuiz === model else { return }
            model.applyInitialState(state)
        } catch {
            Log.dashboard.warning("Quiz snapshot fetch failed: \(error)")
            guard musicQuiz === model else { return }
            model.markSnapshotUnavailable()
        }
    }

    private func fetchNowPlayingSnapshot(
        connection: any MACommandSending, model: NowPlayingModel
    ) async {
        do {
            let players = try await connection.request("players/all", as: [Player].self)
            let queues = try await connection.request("player_queues/all", as: [PlayerQueue].self)
            // The picker takes any fresh snapshot; the Now Playing model only
            // its own (a switch away while fetching makes this one stale).
            playerPicker?.applySnapshot(players: players, queues: queues)
            guard nowPlaying === model else { return }
            model.applySnapshot(players: players, queues: queues, now: Date())
        } catch {
            Log.dashboard.warning("Snapshot fetch failed: \(error)")
        }
    }

    private func fetchDashboardSessions(connection: any MACommandSending) async {
        guard let generation = router.generation else { return }
        do {
            let sessions = try await connection.request(
                "dashboard/sessions", as: [DashboardSession].self
            )
            router.handleSessions(sessions, generation: generation)
        } catch let error as MAApiError where error.errorCode == MAApiError.Code.invalidCommand {
            // Older server without the dashboard controller: URI-only lifecycle.
            router.handleSessionTrackingUnavailable()
        } catch {
            Log.dashboard.debug("dashboard/sessions unavailable: \(error)")
        }
    }

    func handleSessionStatus(_ status: MASessionStatus) {
        switch status {
        case .connecting:
            if case .showingDashboard = phase { return }
            if phase != .reconnecting { setPhase(.connecting) }
        case .connected(_, let auth):
            canControlPlayers = auth.user?.canControlPlayers ?? (auth.mode == .durable)
            let origin = activeServerOrigin
            let token = auth.token
            Task { [artworkLoader] in
                await artworkLoader.configure(origin: origin, bearerToken: token)
            }
            if let type = router.activeType {
                setPhase(.showingDashboard(type))
            }
        case .reconnecting:
            setPhase(.reconnecting)
        case .stopped(let reason):
            switch reason {
            case .requested:
                break
            case .authFailed(let message):
                enterError(message: message)
            }
        }
    }

    private func handleSessionEvent(_ event: EventMessage) {
        switch event.event {
        case .dashboardSessionsUpdated:
            guard let generation = router.generation else { return }
            guard let sessions: [DashboardSession] = event.decodeData() else { return }
            router.handleSessions(sessions, generation: generation)
        default:
            applyServerEvent(event)
        }
    }

    /// Route a server event into the active dashboard's state source.
    func applyServerEvent(_ event: EventMessage, now: Date = Date()) {
        if let party = partyDashboard {
            party.apply(event: event, now: now)
            if let playback = party.playback, playback.needsResync {
                playback.clearResyncFlag()
                guard let session else { return }
                Task { [weak self] in
                    await self?.fetchPartyPlayback(
                        connection: session, playback: playback, owner: party
                    )
                }
            }
            return
        }
        if let quiz = musicQuiz {
            // A game_removed event returns the dashboard to idle.
            if quiz.apply(event: event) {
                router.hide()
            }
            return
        }
        playerPicker?.apply(event: event)
        guard let model = nowPlaying else { return }
        model.apply(event: event, now: now)
        if model.needsResync {
            model.clearResyncFlag()
            guard let session else { return }
            Task { [weak self] in
                await self?.fetchNowPlayingSnapshot(connection: session, model: model)
            }
        }
    }

    private func teardownSession() {
        for task in sessionTasks {
            task.cancel()
        }
        sessionTasks.removeAll()
        if let session {
            let sessionToClose = session
            Task { await sessionToClose.stop() }
        }
        session = nil
        nowPlaying = nil
        playerPicker = nil
        partyDashboard = nil
        musicQuiz = nil
        activeServerOrigin = nil
        canControlPlayers = false
        Task { await artworkLoader.configure(origin: nil, bearerToken: nil) }
    }

    // MARK: - Player selection and transport

    /// The players the picker should offer, with the displayed player marked as
    /// selected. Empty until the picker has a snapshot; a player-filtered guest
    /// session yields just the permitted player(s).
    public var playerPickerEntries: [PlayerListEntry] {
        playerPicker?.entries(selectedPlayerId: nowPlaying?.playerId) ?? []
    }

    /// Switch the Now Playing dashboard to another player. The previous model
    /// is detached — its identity acts as the staleness token, so snapshots and
    /// events still in flight for it are rejected — and the new player gets a
    /// fresh snapshot before its events apply.
    public func selectPlayer(_ playerId: String) {
        guard playerId != nowPlaying?.playerId else { return }
        let model = NowPlayingModel(playerId: playerId)
        nowPlaying = model
        guard let session else { return }
        Task { [weak self] in
            await self?.fetchNowPlayingSnapshot(connection: session, model: model)
        }
    }

    /// Send a transport action for the displayed player: local state updates
    /// optimistically, the command goes out in the background and the server's
    /// events reconcile the outcome. Never blocks the UI on the round-trip.
    public func sendTransport(_ action: TransportAction) {
        guard canControlPlayers, let model = nowPlaying else { return }
        // Optimistic UI is applied up front and independently of the connection;
        // a command that cannot be sent just lets the override expire on its own.
        model.applyOptimistic(action, now: Date())
        guard let session else { return }
        let targetId = model.targetQueueId
        let controls = PlayerControls(connection: session)
        Task {
            do {
                switch action {
                case .playPause:
                    try await controls.playPause(playerId: targetId)
                case .stop:
                    try await controls.stop(playerId: targetId)
                case .next:
                    try await controls.next(playerId: targetId)
                case .previous:
                    try await controls.previous(playerId: targetId)
                case .seek(let position):
                    try await controls.seek(playerId: targetId, position: position)
                }
            } catch {
                Log.dashboard.warning("Transport command failed: \(error)")
            }
        }
    }

    /// Seek by a relative offset (e.g. the ±15s transport buttons). Resolves the
    /// absolute target against the live position and sends it as a seek; a no-op
    /// when the current item has no seekable duration (live radio).
    public func sendSeekRelative(_ delta: Double) {
        guard let model = nowPlaying,
            let target = model.seekTarget(delta: delta, now: Date())
        else { return }
        sendTransport(.seek(position: target))
    }

    // MARK: - Setup flow

    public var configuredServer: ConfiguredServer? {
        guard let serverId = defaults.string(forKey: "server.id"),
            let originString = defaults.string(forKey: "server.origin"),
            let origin = URL(string: originString)
        else { return nil }
        let name = defaults.string(forKey: "server.name") ?? "Music Assistant"
        return ConfiguredServer(serverId: serverId, origin: origin, name: name)
    }

    /// Probe a candidate server (from discovery or manual entry) for the login step.
    public func selectServer(origin: URL) async {
        setupBusy = true
        setupError = nil
        defer { setupBusy = false }
        do {
            let info = try await identityProbe.probe(origin: origin)
            switch ServerCompatibility.check(info) {
            case .compatible:
                pendingServer = info
                pendingOrigin = origin
            case .serverTooOld:
                setupError = "This Music Assistant server is too old for this app"
            case .appTooOld:
                setupError = "This app is too old for this Music Assistant server"
            }
        } catch {
            setupError = "Could not reach a Music Assistant server at this address"
        }
    }

    public func cancelServerSelection() {
        pendingServer = nil
        pendingOrigin = nil
        setupError = nil
    }

    /// Log in with credentials against the pending server and store a durable token.
    public func login(username: String, password: String) async {
        guard let origin = pendingOrigin, let info = pendingServer else { return }
        setupBusy = true
        setupError = nil
        defer { setupBusy = false }
        let client = MAWebSocketClient()
        do {
            _ = try await client.connect(origin: origin)
            let deviceName = "Apple TV (\(UIDevice.current.name))"
            let result = try await LoginService.login(
                connection: client,
                username: username,
                password: password,
                deviceName: deviceName
            )
            await client.close()
            tokenStore.setToken(result.token, forServer: info.serverId)
            defaults.set(info.serverId, forKey: "server.id")
            defaults.set(origin.absoluteString, forKey: "server.origin")
            defaults.set(info.name ?? "Music Assistant", forKey: "server.name")
            pendingServer = nil
            pendingOrigin = nil
            setPhase(.idle)
        } catch let error as LoginError {
            await client.close()
            if case .failed(let message) = error {
                setupError = message
            }
        } catch {
            await client.close()
            setupError = "Could not connect to the server"
        }
    }

    public func forgetServer() {
        if let configured = configuredServer {
            tokenStore.removeToken(forServer: configured.serverId)
        }
        clearConfiguredServer()
        dismissToIdle()
        setPhase(.setup)
    }

    // MARK: - Private helpers

    /// Show an error and end the dashboard session, so the next show intent
    /// starts fresh instead of landing as an idempotent repeat.
    private func enterError(message: String) {
        teardownSession()
        router.reset()
        setPhase(.error(message: message))
    }

    private func clearConfiguredServer() {
        defaults.removeObject(forKey: "server.id")
        defaults.removeObject(forKey: "server.origin")
        defaults.removeObject(forKey: "server.name")
    }

    private func setPhase(_ newPhase: AppPhase) {
        phase = newPhase
        // Keep the screen awake only while a dashboard is actively displayed.
        let dashboardVisible: Bool
        switch newPhase {
        case .showingDashboard, .reconnecting:
            dashboardVisible = nowPlaying != nil || partyDashboard != nil || musicQuiz != nil
        default:
            dashboardVisible = false
        }
        UIApplication.shared.isIdleTimerDisabled = dashboardVisible
    }
}

#if DEBUG
// MARK: - Screen gallery

extension AppState {
    /// Show a screen-gallery scene: canned state, no network.
    func showGallery(_ state: GalleryState) {
        discovery.showCandidates(state.discoveredServers)
        pendingServer = state.pendingServer
        pendingOrigin = state.pendingServer == nil ? nil : state.serverOrigin
        activeServerOrigin = state.serverOrigin
        nowPlaying = state.nowPlaying
        playerPicker = state.playerPicker
        partyDashboard = state.partyDashboard
        musicQuiz = state.musicQuiz
        canControlPlayers = state.canControlPlayers
        setPhase(state.phase)
    }

    /// Report `server` as the configured server for this process only.
    private func overrideConfiguredServer(_ server: ConfiguredServer) {
        // The argument domain outranks a saved server and is never written to disk.
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["server.id"] = server.serverId
        arguments["server.origin"] = server.origin.absoluteString
        arguments["server.name"] = server.name
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }
}
#endif
