import Foundation
import MusicAssistantKit
import SwiftUI
import UIKit

/// Top-level presentation state of the app.
public enum AppPhase: Equatable {
    case setup
    case home
    case connecting
    case showingDashboard(DashboardType)
    case reconnecting
    case error(message: String)
    /// A cast or server this app cannot show; `savedServer` when the reason is
    /// the saved server, which can then be signed out of.
    case unsupported(reason: String, savedServer: Bool)
}

/// What the sign-in step offers.
public enum SignInMethod: Equatable, Sendable {
    /// A code that the user approves on another device.
    case code
    case password
}

/// Persisted (non-secret) configuration of the selected server.
public struct ConfiguredServer: Equatable, Sendable {
    public let serverId: String
    public let origin: URL
    public let name: String
}

/// Central state machine: routes launch intents, owns the one session at a time
/// (connection, auth, snapshot, events) and drives which screen is visible.
///
/// On home, and in a dashboard opened from home, that is the home session to the
/// saved server, signed in with the stored token. A cast replaces it with the
/// cast's own session; when the cast ends the home session starts again.
@MainActor
@Observable
final class AppState: DashboardRouterDelegate {
    public private(set) var phase: AppPhase = .setup

    // Setup flow state (SetupView bindings)
    public var setupBusy = false
    public var setupError: String?
    public private(set) var pendingServer: ServerInfo?
    public private(set) var pendingOrigin: URL?
    public private(set) var signInMethod: SignInMethod = .password
    /// Whether the pending server can sign in with a code.
    private var offersCode = false
    /// The sign-in whose code is on screen. Nil while there is none to show.
    public private(set) var deviceSignIn: DeviceSignIn?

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
    /// The home screen's state while the home session runs: on home and in a
    /// dashboard opened from home. Nil without a saved server and during a cast.
    public private(set) var home: HomeModel?
    private(set) var activeServerOrigin: URL?
    /// The player the user chose to play search results on. Kept until signing out.
    private var chosenSearchPlayerId: String?
    /// The start of the search result clicked last. Cancelled, it shows nothing more.
    private var searchPlay: Task<Void, Never>?

    private let tokenStore: any TokenStore
    private let defaults: UserDefaults
    private let identityProbe: ServerIdentityProbe
    /// How long a later server address that answers waits for an earlier,
    /// preferred one to answer too.
    private let addressProbeGrace: Duration
    private let transport: any MATransportConnecting
    private let setIdleTimerDisabled: @MainActor (Bool) -> Void
    private let readDeviceAddresses: () -> Set<RoutableIPAddress>
    /// The addresses of this Apple TV when the session last connected.
    private var deviceAddresses: Set<RoutableIPAddress> = []
    private var session: MASession?
    private var sessionTasks: [Task<Void, Never>] = []
    private var lastIntent: LaunchIntent?
    /// Advanced by every open and close from home, so an open still waiting for
    /// its snapshot knows a later one superseded it.
    private var homeNavigation = 0

    init(
        tokenStore: any TokenStore = KeychainTokenStore(),
        defaults: UserDefaults = .standard,
        identityProbe: ServerIdentityProbe = ServerIdentityProbe(),
        addressProbeGrace: Duration = .milliseconds(1500),
        transport: any MATransportConnecting = URLSessionWebSocketTransport(),
        setIdleTimerDisabled: @escaping @MainActor (Bool) -> Void = {
            UIApplication.shared.isIdleTimerDisabled = $0
        },
        readDeviceAddresses: @escaping () -> Set<RoutableIPAddress> =
            RoutableIPAddress.ofThisDevice
    ) {
        self.tokenStore = tokenStore
        self.defaults = defaults
        self.identityProbe = identityProbe
        self.addressProbeGrace = addressProbeGrace
        self.transport = transport
        self.setIdleTimerDisabled = setIdleTimerDisabled
        self.readDeviceAddresses = readDeviceAddresses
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
        enterHome()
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
                reason: String(
                    localized: "The \(type.rawValue) dashboard is not available yet",
                    comment: "A dashboard is a full-screen display on the TV. %@ is its technical name, such as now_playing."
                )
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
        enterHome()
    }

    public func routerEnterUnsupported(reason: String) {
        enterUnsupported(reason: reason, savedServer: false)
    }

    // MARK: - Error/unsupported recovery

    public func retry() {
        if let lastIntent {
            router.reset()
            router.handleParseResult(.show(lastIntent))
        } else {
            dismissToHome()
        }
    }

    public func dismissToHome() {
        router.reset()
        enterHome()
    }

    // MARK: - Home

    /// Open Now Playing for a player on the home session.
    public func openPlayer(_ playerId: String) {
        openPlayerDashboard(playerId)
    }

    /// Open the Party dashboard on the home session.
    public func openParty() {
        openDashboard(.party, playerId: nil, from: .party)
    }

    /// Open the Music Quiz dashboard on the home session.
    public func openMusicQuiz() {
        openDashboard(.musicQuiz, playerId: nil, from: .musicQuiz)
    }

    /// Open the search screen, without the text of an earlier search. A no-op for a
    /// user who may not control players.
    public func openSearch() {
        guard canControlPlayers, let home else { return }
        searchPlay?.cancel()
        home.search.clear()
        home.path.append(.search)
    }

    /// The player a search result plays on. Nil without players.
    public var searchPlayer: PlayerListEntry? {
        home?.searchPlayer(chosenId: chosenSearchPlayerId)
    }

    /// Choose the player that search results play on. A result that is still being
    /// started on another player plays there, without opening Now Playing.
    public func chooseSearchPlayer(_ playerId: String) {
        let isOther = playerId != searchPlayer?.playerId
        chosenSearchPlayerId = playerId
        guard isOther else { return }
        searchPlay?.cancel()
        home?.search.forgetStart()
    }

    /// Play a search result on `searchPlayer` and open that player's Now Playing. When
    /// it cannot be played the search screen stays and shows that. A result clicked
    /// while another one is still being started takes its place.
    func playSearchResult(_ item: SearchItem) {
        guard canControlPlayers, let home, let session, let playerId = searchPlayer?.playerId,
            home.search.starting != item
        else { return }
        searchPlay?.cancel()
        home.search.start(item)
        searchPlay = Task {
            do {
                try await MusicSearchClient(connection: session).play(
                    uri: item.uri, queueId: playerId
                )
            } catch {
                guard !Task.isCancelled else { return }
                Log.dashboard.warning("Playing a search result failed: \(error)")
                home.search.finishStarting(failed: true)
                return
            }
            guard !Task.isCancelled else { return }
            // Whoever left the search screen or this server meanwhile stays where they are.
            if self.home === home, home.path.last == .search {
                await openPlayerDashboard(playerId)?.value
            }
            guard !Task.isCancelled else { return }
            home.search.finishStarting(failed: false)
        }
    }

    /// Leave the visible dashboard (the Menu button): one opened from home
    /// returns to home on the same session, a cast is dismissed.
    public func closeDashboard() {
        guard home != nil else {
            dismissToHome()
            return
        }
        homeNavigation += 1
        clearDashboardModels()
        setPhase(.home)
    }

    /// Start the home session afresh, e.g. after the server could not be reached.
    public func retryHome() {
        enterHome()
    }

    /// The dashboard type whose state source is live, if any.
    public var openDashboardType: DashboardType? {
        if nowPlaying != nil { return .nowPlaying }
        if partyDashboard != nil { return .party }
        if musicQuiz != nil { return .musicQuiz }
        return nil
    }

    /// Reduce a status of the home session. A server this app cannot work with
    /// shows the unsupported state. When the server refused the stored token the
    /// saved sign-in is gone: back to setup to sign in again. Any other failed
    /// sign-in keeps it, and home shows that the server refused the sign-in.
    func handleHomeSessionStatus(_ status: MASessionStatus) {
        home?.apply(status)
        switch status {
        case .connected(let info, let auth):
            if let reason = Self.incompatibility(of: info) {
                enterUnsupported(reason: reason, savedServer: true)
                return
            }
            applySignIn(auth)
        case .stopped(.authFailed):
            // The authenticator removes the token the server refused.
            guard let server = configuredServer,
                tokenStore.token(forServer: server.serverId) == nil
            else { return }
            signOut()
            setupError = String(
                localized: "The sign-in for \(server.name) is no longer valid. Please sign in again.",
                comment: "%@ is the name of the server."
            )
        case .connecting, .reconnecting, .stopped(.requested):
            break
        }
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
                self.enterError(
                    message: String(localized: "Could not reach the Music Assistant server")
                )
                return
            }
            guard self.router.generation == generation else { return }
            if let reason = Self.incompatibility(of: info) {
                self.routerEnterUnsupported(reason: reason)
                return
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
        startSession(
            origin: origin,
            authenticator: authenticator,
            snapshot: { [weak self] connection in
                await self?.runSnapshot(connection: connection)
            },
            onStatus: { [weak self] in self?.handleSessionStatus($0) },
            onEvent: { [weak self] in self?.handleSessionEvent($0) }
        )
    }

    /// Create and start the session, delivering its statuses and events to the
    /// given handlers until it is torn down.
    private func startSession(
        origin: URL,
        authenticator: DashboardAuthenticator,
        snapshot: @escaping @Sendable (any MACommandSending) async -> Void,
        onStatus: @escaping @MainActor (MASessionStatus) -> Void,
        onEvent: @escaping @MainActor (EventMessage) -> Void
    ) {
        let session = MASession(
            origin: origin,
            transport: transport,
            authenticator: authenticator,
            snapshotHook: { [weak self] connection, _ in
                await self?.refreshDeviceAddresses()
                await snapshot(connection)
            }
        )
        self.session = session

        let statusTask = Task {
            for await status in await session.statuses() {
                onStatus(status)
            }
        }
        let eventTask = Task {
            for await event in await session.events() {
                onEvent(event)
            }
        }
        sessionTasks.append(contentsOf: [statusTask, eventTask])
        Task { await session.start() }
    }

    private func refreshDeviceAddresses() {
        deviceAddresses = readDeviceAddresses()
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

    /// Fetch the Party dashboard's public state: configuration, join URL, the
    /// party queue's playback and what is queued around the current song. The
    /// karaoke lyrics follow in the background.
    private func fetchPartySnapshot(
        connection: any MACommandSending, model: PartyDashboardModel
    ) async {
        let client = PartyDashboardClient(connection: connection)
        await PartyDashboardSync.refresh(model, client: client) { self.serverOffset }
        updateIdleTimer()
        startPartySync(model)
    }

    /// Start the pending work of the Party dashboard on screen, if any, without
    /// waiting for it.
    private func startPartySync(_ model: PartyDashboardModel) {
        guard partyDashboard === model, !model.pendingWork.isEmpty, let session else { return }
        let client = PartyDashboardClient(connection: session)
        Task {
            await PartyDashboardSync.run(model, client: client) { self.serverOffset }
            updateIdleTimer()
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
            model.applyInitialState(state, serverOffset: serverOffset)
            updateIdleTimer()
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
            playerPicker?.applySnapshot(
                players: players, queues: queues, deviceAddresses: deviceAddresses
            )
            guard nowPlaying === model else { return }
            model.applySnapshot(
                players: players, queues: queues, now: Date(), serverOffset: serverOffset
            )
            updateIdleTimer()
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
            applySignIn(auth)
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

    /// Route a server event into the player list and the active dashboard's
    /// state source.
    func applyServerEvent(_ event: EventMessage, now: Date = Date()) {
        defer { updateIdleTimer() }
        playerPicker?.apply(event: event)
        if let party = partyDashboard {
            party.apply(event: event, now: now, serverOffset: serverOffset)
            startPartySync(party)
            return
        }
        if let quiz = musicQuiz {
            quiz.apply(event: event, serverOffset: serverOffset)
            return
        }
        guard let model = nowPlaying else { return }
        model.apply(event: event, now: now, serverOffset: serverOffset)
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
        home = nil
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
        home?.lastOpened = .player(playerId)
        guard let session else { return }
        Task { [weak self] in
            await self?.fetchNowPlayingSnapshot(connection: session, model: model)
        }
    }

    /// Send a transport action for the displayed player: local state updates
    /// optimistically, the command goes out in the background and the server's
    /// events reconcile the outcome. Never blocks the UI on the round-trip.
    public func sendTransport(_ action: TransportAction) {
        guard let model = nowPlaying else { return }
        sendTransport(action, to: model)
    }

    /// The Siri Remote's Play/Pause button on the Party dashboard: toggle the
    /// party player (or stop its live stream), exactly as Now Playing does for
    /// its player. A no-op without a party player or the right to control it.
    public func sendPartyPlayPause() {
        guard canControlPlayers, let model = partyDashboard?.playback else { return }
        let presentation = model.presentation
        guard presentation.kind == .playing,
            let action = NowPlayingInteraction.onPlayPause(
                overlay: .none, controls: model.controls,
                playbackState: presentation.playbackState
            ).action
        else { return }
        sendTransport(action, to: model)
    }

    private func sendTransport(_ action: TransportAction, to model: NowPlayingModel) {
        guard canControlPlayers else { return }
        // Optimistic UI is applied up front and independently of the connection;
        // a command that cannot be sent just lets the override expire on its own.
        model.applyOptimistic(action, now: Date())
        guard let session else { return }
        let targetId = model.targetQueueId
        Task { await Self.dispatch(action, targetId: targetId, over: session) }
    }

    /// Send `action` as a player command for `targetId`; a failure is logged.
    nonisolated static func dispatch(
        _ action: TransportAction, targetId: String, over connection: any MACommandSending
    ) async {
        let controls = PlayerControls(connection: connection)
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

    /// Probe a server (from discovery or manual entry) for the login step.
    ///
    /// `origins` are the addresses to try for the one server, preferred first; the
    /// login step uses the one that answers, preferring a compatible server.
    public func selectServer(origins: [URL]) async {
        setupBusy = true
        setupError = nil
        defer { setupBusy = false }
        guard let answer = await firstAnswer(among: origins) else {
            setupError = String(
                localized: "Could not reach a Music Assistant server at this address"
            )
            return
        }
        switch ServerCompatibility.check(answer.info) {
        case .compatible:
            pendingServer = answer.info
            pendingOrigin = answer.origin
            offersCode = answer.info.schemaVersion >= AppSchema.deviceSignIn
            signInMethod = offersCode ? .code : .password
        case .serverTooOld:
            setupError = String(
                localized: "This Music Assistant server is too old for this app"
            )
        case .appTooOld:
            setupError = String(
                localized: "This app is too old for this Music Assistant server"
            )
        }
    }

    public func cancelServerSelection() {
        pendingServer = nil
        pendingOrigin = nil
        deviceSignIn = nil
        setupError = nil
    }

    /// Offer the username and password form instead of a code.
    public func usePassword() {
        signInMethod = .password
        deviceSignIn = nil
        setupError = nil
    }

    /// Go back from the username and password form: to the code when the server offers
    /// that, else to choosing a server. A sign-in that is running is waited for.
    public func leavePasswordForm() {
        guard offersCode else {
            cancelServerSelection()
            return
        }
        // the code screen starts a sign-in of its own, so never next to a running one
        guard !setupBusy else { return }
        signInMethod = .code
        setupError = nil
    }

    /// Sign in to the pending server with a code that the user approves on another
    /// device. `deviceSignIn` is what to show meanwhile; a code that was denied or has
    /// expired is followed by a new one. A code that is on screen already is kept, so
    /// a sign-in that was interrupted goes on where it was.
    ///
    /// Returns once signed in or when it fails, and changes nothing more when its task
    /// is cancelled.
    public func signInWithCode() async {
        guard let origin = pendingOrigin, let info = pendingServer else { return }
        setupError = nil
        let client = MAWebSocketClient(transport: transport)
        do {
            _ = try await client.connect(origin: origin)
            let result = try await approvedSignIn(over: client)
            await client.close()
            try Task.checkCancellation()
            completeSignIn(result, origin: origin, info: info)
        } catch {
            await client.close()
            guard !Task.isCancelled else { return }
            let apiError = error as? MAApiError
            if apiError?.errorCode == MAApiError.Code.invalidCommand {
                offersCode = false
                usePassword()
                return
            }
            deviceSignIn = nil
            setupError = apiError?.details ?? String(localized: "Could not connect to the server")
        }
    }

    /// Log in with credentials against the pending server and store a durable token.
    public func login(username: String, password: String) async {
        guard let origin = pendingOrigin, let info = pendingServer else { return }
        setupBusy = true
        setupError = nil
        defer { setupBusy = false }
        let client = MAWebSocketClient(transport: transport)
        do {
            _ = try await client.connect(origin: origin)
            let result = try await LoginService.login(
                connection: client,
                username: username,
                password: password,
                deviceName: Self.deviceName()
            )
            await client.close()
            completeSignIn(result, origin: origin, info: info)
        } catch let error as LoginError {
            await client.close()
            if case .failed(let message) = error {
                setupError = message
            }
        } catch {
            await client.close()
            setupError = String(localized: "Could not connect to the server")
        }
    }

    /// Sign out: remove the stored token and the saved server, end the session
    /// and go to setup, where a (different) server can be chosen.
    public func signOut() {
        if let configured = configuredServer {
            tokenStore.removeToken(forServer: configured.serverId)
        }
        clearConfiguredServer()
        chosenSearchPlayerId = nil
        teardownSession()
        router.reset()
        setPhase(.setup)
    }

    // MARK: - Private helpers

    /// The name of this Apple TV's sign-in on the server, at most the 64 characters
    /// (Unicode code points) the server takes.
    static func deviceName(for name: String = UIDevice.current.name) -> String {
        String("Apple TV (\(name))".unicodeScalars.prefix(64))
    }

    /// Show codes until the user approves one, and return that sign-in.
    private func approvedSignIn(
        over client: MAWebSocketClient
    ) async throws -> LoginService.Result {
        // the code on screen goes first: the user may have approved it meanwhile
        var shown = deviceSignIn
        while true {
            let signIn: DeviceSignIn
            if let shown {
                signIn = shown
            } else {
                signIn = try await DeviceSignInService.start(
                    connection: client, deviceName: Self.deviceName()
                )
                try Task.checkCancellation()
                deviceSignIn = signIn
            }
            shown = nil
            let outcome = try await DeviceSignInService.outcome(
                of: signIn, connection: client, deviceName: Self.deviceName()
            )
            switch outcome {
            case .approved(let result): return result
            case .denied(let reason): setupError = reason
            case .expired: setupError = nil
            }
        }
    }

    /// Save the server with the token of its sign-in and go to home.
    private func completeSignIn(_ result: LoginService.Result, origin: URL, info: ServerInfo) {
        tokenStore.setToken(result.token, forServer: info.serverId)
        defaults.set(info.serverId, forKey: "server.id")
        defaults.set(origin.absoluteString, forKey: "server.origin")
        defaults.set(info.name ?? "Music Assistant", forKey: "server.name")
        cancelServerSelection()
        enterHome()
    }

    /// Show home on a fresh home session, or setup without a saved server.
    private func enterHome() {
        teardownSession()
        guard let server = configuredServer else {
            setPhase(.setup)
            return
        }
        let home = HomeModel()
        self.home = home
        playerPicker = home.players
        activeServerOrigin = server.origin
        setPhase(.home)
        startSession(
            origin: server.origin,
            authenticator: DashboardAuthenticator(tokenStore: tokenStore, viewerCode: nil),
            snapshot: { [weak self] connection in
                await self?.runHomeSnapshot(connection: connection)
            },
            onStatus: { [weak self] in self?.handleHomeSessionStatus($0) },
            onEvent: { [weak self] in self?.handleHomeSessionEvent($0) }
        )
        if let session { home.search.connect(to: session) }
    }

    @discardableResult
    private func openPlayerDashboard(_ playerId: String) -> Task<Void, Never>? {
        home?.lastOpenedPlayerId = playerId
        return openDashboard(.nowPlaying, playerId: playerId, from: .player(playerId))
    }

    /// Show a dashboard on the home session. While connected it appears once its
    /// snapshot is in, so it never flashes an empty state; otherwise right away,
    /// filled by the snapshot of the next connect. Returns the wait for the snapshot.
    @discardableResult
    private func openDashboard(
        _ type: DashboardType, playerId: String?, from item: HomeModel.Item
    ) -> Task<Void, Never>? {
        guard phase == .home, let home, let session else { return nil }
        home.lastOpened = item
        homeNavigation += 1
        let navigation = homeNavigation
        let path = home.path
        clearDashboardModels()
        prepareDashboard(for: type, playerId: playerId)
        guard home.connection == .connected else {
            setPhase(.showingDashboard(type))
            return nil
        }
        return Task { [weak self] in
            await self?.runSnapshot(connection: session)
            // Skip when something else was opened or closed, a screen on top of home was
            // opened or left, or the home session ended meanwhile.
            guard let self, self.phase == .home, self.home === home,
                self.homeNavigation == navigation, home.path == path
            else { return }
            self.setPhase(.showingDashboard(type))
        }
    }

    /// Runs after every (re)connect of the home session: the server's features,
    /// the players and the open dashboard, if any.
    private func runHomeSnapshot(connection: any MACommandSending) async {
        await fetchProviders(connection: connection)
        // An open Now Playing fetches the players itself, for the picker as well.
        if nowPlaying == nil {
            await fetchPlayers(connection: connection)
        }
        await runSnapshot(connection: connection)
    }

    private func fetchPlayers(connection: any MACommandSending) async {
        guard let picker = playerPicker else { return }
        do {
            let players = try await connection.request("players/all", as: [Player].self)
            let queues = try await connection.request("player_queues/all", as: [PlayerQueue].self)
            picker.applySnapshot(
                players: players, queues: queues, deviceAddresses: deviceAddresses
            )
        } catch {
            Log.dashboard.warning("Player list fetch failed: \(error)")
        }
    }

    /// Fetch the loaded providers, which tell whether Party and Music Quiz exist.
    private func fetchProviders(connection: any MACommandSending) async {
        guard let home else { return }
        do {
            home.applyProviders(
                try await connection.request("providers", as: [ProviderInstance].self)
            )
        } catch {
            Log.dashboard.warning("Provider list fetch failed: \(error)")
        }
    }

    private func handleHomeSessionEvent(_ event: EventMessage) {
        if event.event == .providersUpdated,
            let providers: [ProviderInstance] = event.decodeData()
        {
            home?.applyProviders(providers)
        }
        applyServerEvent(event)
    }

    /// Take over the signed-in user's rights and sign artwork requests with the
    /// session's token.
    private func applySignIn(_ auth: AuthOutcome) {
        canControlPlayers = auth.user?.canControlPlayers ?? (auth.mode == .durable)
        let origin = activeServerOrigin
        let token = auth.token
        Task { [artworkLoader] in
            await artworkLoader.configure(origin: origin, bearerToken: token)
        }
    }

    /// Probe all `origins` at once and pick the one to use with its server info, or
    /// nil when none answers. A compatible server beats an incompatible one, and an
    /// earlier origin a later one; a later compatible answer waits at most
    /// `addressProbeGrace` for the earlier origins to finish.
    private func firstAnswer(among origins: [URL]) async -> (origin: URL, info: ServerInfo)? {
        enum Event: Sendable {
            case probed(index: Int, info: ServerInfo?)
            case graceElapsed
        }
        let probe = identityProbe
        let grace = addressProbeGrace
        return await withTaskGroup(of: Event.self) { group in
            for (index, origin) in origins.enumerated() {
                group.addTask {
                    .probed(index: index, info: try? await probe.probe(origin: origin))
                }
            }
            var running = Set(origins.indices)
            var answers: [Int: ServerInfo] = [:]
            var graceStarted = false
            var graceElapsed = false
            for await event in group {
                switch event {
                case .probed(let index, let info):
                    running.remove(index)
                    answers[index] = info
                case .graceElapsed:
                    graceElapsed = true
                }
                let compatible = answers.filter { ServerCompatibility.check($0.value) == .compatible }
                guard let best = compatible.keys.min() else { continue }
                if graceElapsed || !running.contains(where: { $0 < best }) {
                    group.cancelAll()
                    return (origins[best], answers[best]!)
                }
                if !graceStarted {
                    graceStarted = true
                    group.addTask {
                        try? await Task.sleep(for: grace)
                        return .graceElapsed
                    }
                }
            }
            // No compatible server answered: report the preferred incompatible one.
            return answers.keys.min().map { (origins[$0], answers[$0]!) }
        }
    }

    /// Why this app cannot work with the server, or nil when it can.
    private static func incompatibility(of info: ServerInfo) -> String? {
        switch ServerCompatibility.check(info) {
        case .compatible:
            nil
        case .serverTooOld:
            String(
                localized: "The Music Assistant server is too old for this app; please update it",
                comment: "\"it\" is the server."
            )
        case .appTooOld:
            String(
                localized: "This app is too old for the Music Assistant server; please update it",
                comment: "\"it\" is the app."
            )
        }
    }

    /// Show an error and end the dashboard session, so the next show intent
    /// starts fresh instead of landing as an idempotent repeat.
    private func enterError(message: String) {
        teardownSession()
        router.reset()
        setPhase(.error(message: message))
    }

    /// Show the unsupported state and end the session.
    private func enterUnsupported(reason: String, savedServer: Bool) {
        teardownSession()
        router.reset()
        setPhase(.unsupported(reason: reason, savedServer: savedServer))
    }

    private func clearConfiguredServer() {
        defaults.removeObject(forKey: "server.id")
        defaults.removeObject(forKey: "server.origin")
        defaults.removeObject(forKey: "server.name")
    }

    /// The current session's server clock minus the device clock, in seconds.
    private var serverOffset: TimeInterval {
        session?.clock.offset ?? 0
    }

    private func setPhase(_ newPhase: AppPhase) {
        phase = newPhase
        updateIdleTimer()
    }

    /// Keep the screen awake while a dashboard shows: a cast always, one opened
    /// from home only while it has something live.
    private func updateIdleTimer() {
        let awake: Bool
        switch phase {
        case .showingDashboard, .reconnecting:
            if home == nil {
                awake = openDashboardType != nil
            } else {
                let now = Date()
                awake =
                    nowPlaying?.effectivePlaybackState(now: now) == .playing
                    || partyDashboard?.playback?.effectivePlaybackState(now: now) == .playing
                    || musicQuiz?.state != nil
            }
        default:
            awake = false
        }
        setIdleTimerDisabled(awake)
    }
}

#if DEBUG
// MARK: - Screen gallery

extension AppState {
    /// Show a screen-gallery scene: canned state, no network.
    func showGallery(_ state: GalleryState) {
        discovery.showCandidates(state.discoveredServers)
        pendingServer = state.pendingServer
        // Without an origin the sign-in step stays off the network.
        pendingOrigin = nil
        signInMethod = state.deviceSignIn == nil ? .password : .code
        deviceSignIn = state.deviceSignIn
        setupError = state.setupError
        activeServerOrigin = state.serverOrigin
        nowPlaying = state.nowPlaying
        playerPicker = state.playerPicker
        partyDashboard = state.partyDashboard
        musicQuiz = state.musicQuiz
        home = state.home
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
