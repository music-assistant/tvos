import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

/// A scripted Music Assistant server: every connection greets with the fixture
/// server info and answers the commands the home session sends.
final class MockServer: MATransportConnecting, @unchecked Sendable {
    private let lock = NSLock()
    private var opened = 0
    private var connections: [MockConnection] = []
    private var _role = "user"
    private var _providers = ["party", "music_quiz"]
    private var _refusesToken = false
    private var _greeting = WireFixtures.serverInfoJSON
    private var _partyPlayer: String?
    private var _quizState = "null"
    private var _dashboardSessions: String?
    private var _holdsPlayers = false
    private var _refusesPlay = false
    private var _holdsPlay = false
    private var _deviceStart: DeviceStart = .unknown
    private var _deviceStatus = "pending"
    private var _clockAhead: TimeInterval?
    private var _queueMeasuredAt: Double?
    private var heldReplies: [(MockConnection, String)] = []
    private var received: [SentCommand] = []

    /// The server info every new connection greets with.
    var greeting: String {
        get { lock.withLock { _greeting } }
        set { lock.withLock { _greeting = newValue } }
    }

    /// The signed-in user's role in the `auth` answer.
    var role: String {
        get { lock.withLock { _role } }
        set { lock.withLock { _role = newValue } }
    }

    /// Domains of the loaded providers in the `providers` answer.
    var providers: [String] {
        get { lock.withLock { _providers } }
        set { lock.withLock { _providers = newValue } }
    }

    /// Answer `auth` with an invalid-token error.
    var refusesToken: Bool {
        get { lock.withLock { _refusesToken } }
        set { lock.withLock { _refusesToken = newValue } }
    }

    /// The player of the party queue in the `party/player` answer.
    var partyPlayer: String? {
        get { lock.withLock { _partyPlayer } }
        set { lock.withLock { _partyPlayer = newValue } }
    }

    /// The `music_quiz/public_state` answer.
    var quizState: String {
        get { lock.withLock { _quizState } }
        set { lock.withLock { _quizState = newValue } }
    }

    /// The `dashboard/sessions` answer; nil leaves the command unknown, like a
    /// server without dashboard sessions.
    var dashboardSessions: String? {
        get { lock.withLock { _dashboardSessions } }
        set { lock.withLock { _dashboardSessions = newValue } }
    }

    /// How far the server's clock runs ahead of the device's; nil leaves `time`
    /// unknown, like a server without the command.
    var clockAhead: TimeInterval? {
        get { lock.withLock { _clockAhead } }
        set { lock.withLock { _clockAhead = newValue } }
    }

    /// When the queue's position was measured, on the server's clock; nil keeps
    /// the fixture's timestamp.
    var queueMeasuredAt: Double? {
        get { lock.withLock { _queueMeasuredAt } }
        set { lock.withLock { _queueMeasuredAt = newValue } }
    }

    /// Hold the answers to `players/all` back until `releaseHeldReply()`.
    var holdsPlayers: Bool {
        get { lock.withLock { _holdsPlayers } }
        set { lock.withLock { _holdsPlayers = newValue } }
    }

    /// Answer `player_queues/play_media` with an error.
    var refusesPlay: Bool {
        get { lock.withLock { _refusesPlay } }
        set { lock.withLock { _refusesPlay = newValue } }
    }

    /// Hold the answers to `player_queues/play_media` back until `releaseHeldReply()`.
    var holdsPlay: Bool {
        get { lock.withLock { _holdsPlay } }
        set { lock.withLock { _holdsPlay = newValue } }
    }

    /// How the server answers `auth/device/start`.
    enum DeviceStart {
        /// With a new code each time: "CODE0001", "CODE0002" and so on.
        case code
        /// With the error of a server on which too many sign-ins are open.
        case refused
        /// As a server without the command.
        case unknown
    }

    var deviceStart: DeviceStart {
        get { lock.withLock { _deviceStart } }
        set { lock.withLock { _deviceStart = newValue } }
    }

    /// The status in the next `auth/device/poll` answer. It is "pending" again once
    /// another one was given.
    var deviceStatus: String {
        get { lock.withLock { _deviceStatus } }
        set { lock.withLock { _deviceStatus = newValue } }
    }

    /// Number of answers held back.
    var heldCount: Int { lock.withLock { heldReplies.count } }

    /// The address of the "Kitchen" AirPlay player in the `players/all` answer.
    static let kitchenAddress = "192.0.2.31"

    /// The password `auth/login` accepts.
    static let password = "secret"

    /// Number of connections opened so far.
    var openCount: Int { lock.withLock { opened } }

    /// How often `command` was received so far.
    func count(of command: String) -> Int {
        lock.withLock { received.filter { $0.command == command }.count }
    }

    /// The player of each `command` received so far.
    func players(of command: String) -> [String?] {
        lock.withLock {
            received.filter { $0.command == command }.map { $0.args?["player_id"]?.stringValue }
        }
    }

    /// The arguments of each `command` received so far.
    func arguments(of command: String) -> [[String: JSONValue]?] {
        lock.withLock { received.filter { $0.command == command }.map(\.args) }
    }

    /// The most recently opened connection.
    var lastConnection: MockConnection? { lock.withLock { connections.last } }

    func open(url: URL) async throws -> any MATransportConnection {
        let connection = MockConnection(greeting: greeting)
        connection.onSend { [weak self] text, connection in
            guard let self, let command = SentCommand.parse(text) else { return }
            self.answer(command, on: connection)
        }
        lock.withLock {
            opened += 1
            connections.append(connection)
        }
        return connection
    }

    /// Push a server event to the most recent connection.
    func push(event: String, objectId: String = "", data: String = "null") {
        lastConnection?.push(WireFixtures.eventJSON(event: event, objectId: objectId, data: data))
    }

    /// Send the oldest answer held back.
    func releaseHeldReply() {
        let held = lock.withLock { heldReplies.isEmpty ? nil : heldReplies.removeFirst() }
        held.map { $0.0.push($0.1) }
    }

    private func answer(_ command: SentCommand, on connection: MockConnection) {
        let reply = reply(to: command)
        let held = lock.withLock {
            received.append(command)
            let holds =
                switch command.command {
                case "players/all": _holdsPlayers
                case "player_queues/play_media": _holdsPlay
                default: false
                }
            guard holds else { return false }
            heldReplies.append((connection, reply))
            return true
        }
        if !held { connection.push(reply) }
    }

    private func reply(to command: SentCommand) -> String {
        let id = command.messageId
        switch command.command {
        case "auth":
            if refusesToken {
                return MockReplies.error(messageId: id, code: 23, details: "Invalid token")
            }
            return MockReplies.success(
                messageId: id,
                resultJSON: """
                    {"authenticated":true,"user":{"user_id":"u1","username":"alex",\
                    "role":"\(role)","display_name":"Alex"}}
                    """
            )
        case "auth/login":
            if command.args?["password"]?.stringValue == Self.password {
                return MockReplies.success(
                    messageId: id,
                    resultJSON: """
                        {"success":true,"access_token":"session-token",\
                        "user":{"user_id":"u1","username":"alex","role":"\(role)"}}
                        """
                )
            }
            return MockReplies.success(
                messageId: id,
                resultJSON: #"{"success":false,"error":"Invalid username or password"}"#
            )
        case "auth/device/start" where deviceStart == .code:
            let code = String(format: "CODE%04d", count(of: command.command) + 1)
            return MockReplies.success(
                messageId: id,
                resultJSON: """
                    {"device_code":"secret-\(code)","user_code":"\(code)",\
                    "verification_url":"http://192.0.2.10:8095/?user_code=\(code)",\
                    "expires_in":600,"interval":0.02}
                    """
            )
        case "auth/device/start" where deviceStart == .refused:
            return MockReplies.error(
                messageId: id, code: 25, details: "Too many sign-ins of devices are pending"
            )
        case "auth/device/poll":
            let status = lock.withLock {
                defer { _deviceStatus = "pending" }
                return _deviceStatus
            }
            let result =
                switch status {
                case "pending": #"{"success":false,"status":"pending"}"#
                case "approved":
                    """
                    {"success":true,"status":"approved","access_token":"session-token",\
                    "user":{"user_id":"u1","username":"alex","role":"\(role)"}}
                    """
                default:
                    #"{"success":false,"status":"\#(status)","error":"The sign-in was \#(status)"}"#
                }
            return MockReplies.success(messageId: id, resultJSON: result)
        case "providers":
            return MockReplies.success(
                messageId: id, resultJSON: WireFixtures.providersJSON(domains: providers)
            )
        case "players/all":
            let players = [
                WireFixtures.playerJSON(
                    playerId: "kitchen", name: "Kitchen",
                    identifiers: WireFixtures.airplayIdentifiersJSON(ipAddress: Self.kitchenAddress)
                ),
                WireFixtures.playerJSON(playerId: "bedroom", state: "idle", name: "Bedroom"),
            ]
            return MockReplies.success(
                messageId: id, resultJSON: "[\(players.joined(separator: ","))]"
            )
        case "player_queues/all":
            let queue = queueMeasuredAt.map {
                WireFixtures.playerQueueJSON(queueId: "kitchen", elapsedTimeLastUpdated: $0)
            } ?? WireFixtures.playerQueueJSON(queueId: "kitchen")
            return MockReplies.success(messageId: id, resultJSON: "[\(queue)]")
        case "time" where clockAhead != nil:
            let serverTime = Date().timeIntervalSince1970 + (clockAhead ?? 0)
            return MockReplies.success(messageId: id, resultJSON: "\(serverTime)")
        case "party/config":
            return MockReplies.success(messageId: id, resultJSON: WireFixtures.partyConfigJSON())
        case "party/player":
            return MockReplies.success(
                messageId: id, resultJSON: partyPlayer.map { "\"\($0)\"" } ?? "null"
            )
        case "music_quiz/public_state":
            return MockReplies.success(messageId: id, resultJSON: quizState)
        case "dashboard/sessions" where dashboardSessions != nil:
            return MockReplies.success(messageId: id, resultJSON: dashboardSessions ?? "[]")
        case "music/search":
            return MockReplies.success(messageId: id, resultJSON: WireFixtures.searchResultsJSON)
        case "player_queues/play_media" where !refusesPlay:
            return MockReplies.success(messageId: id, resultJSON: "null")
        case "party/url":
            return MockReplies.success(messageId: id, resultJSON: "null")
        default:
            return MockReplies.error(messageId: id, code: 12, details: "Invalid command")
        }
    }
}

/// The network addresses of the device the app runs on, and how often it read them.
@MainActor
final class DeviceAddresses {
    var current: Set<RoutableIPAddress> = []
    private(set) var readCount = 0

    func read() -> Set<RoutableIPAddress> {
        readCount += 1
        return current
    }
}

/// Records what the app asks of the screen's idle timer.
@MainActor
final class IdleTimerRecorder {
    private(set) var isDisabled = false

    func set(_ disabled: Bool) {
        isDisabled = disabled
    }
}

@MainActor
@Suite("Home session")
struct HomeSessionTests {
    private static let serverId = "3aeb2810c1b34a52"

    enum CastEnd: CaseIterable {
        /// The server hid the dashboard.
        case hidden
        /// The Menu button dismissed it.
        case dismissed
        /// The cast failed and its error was dismissed.
        case errorDismissed
    }

    private func makeAppState(
        server: MockServer = MockServer(), saved: Bool = true,
        http: any HTTPGetting = FailingHTTPGetter(),
        idleTimer: IdleTimerRecorder = IdleTimerRecorder(),
        deviceAddresses: DeviceAddresses = DeviceAddresses()
    ) -> (AppState, InMemoryTokenStore) {
        let defaults = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        let tokens = InMemoryTokenStore()
        if saved {
            defaults.set(Self.serverId, forKey: "server.id")
            defaults.set("http://192.0.2.10:8095", forKey: "server.origin")
            defaults.set("Home", forKey: "server.name")
            tokens.setToken("stored-token", forServer: Self.serverId)
        }
        let appState = AppState(
            tokenStore: tokens,
            defaults: defaults,
            identityProbe: ServerIdentityProbe(http: http),
            transport: server,
            setIdleTimerDisabled: { idleTimer.set($0) },
            readDeviceAddresses: { deviceAddresses.read() }
        )
        return (appState, tokens)
    }

    /// Wait until `condition` holds (the session runs asynchronously).
    private func waitUntil(
        _ description: String, _ condition: () -> Bool,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        for _ in 0..<300 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("timed out waiting until \(description)", sourceLocation: sourceLocation)
    }

    private func connectedHome(
        _ server: MockServer = MockServer(), http: any HTTPGetting = FailingHTTPGetter(),
        idleTimer: IdleTimerRecorder = IdleTimerRecorder(),
        deviceAddresses: DeviceAddresses = DeviceAddresses()
    ) async -> (AppState, InMemoryTokenStore, HomeModel?) {
        let (appState, tokens) = makeAppState(
            server: server, http: http, idleTimer: idleTimer, deviceAddresses: deviceAddresses
        )
        await waitUntil("home is connected") { appState.home?.connection == .connected }
        await waitUntil("the players arrived") { appState.home?.players.hasSnapshot == true }
        return (appState, tokens, appState.home)
    }

    // MARK: - Starting

    @Test("a saved server starts the home session on launch")
    func startsWithSavedServer() async {
        let server = MockServer()
        let (appState, _, home) = await connectedHome(server)
        #expect(appState.phase == .home)
        #expect(server.openCount == 1)
        #expect(home?.playerEntries.map(\.playerId) == ["bedroom", "kitchen"])
        #expect(appState.playerPicker === home?.players)
        let auth = server.lastConnection?.sent.compactMap(SentCommand.parse)
            .first { $0.command == "auth" }
        #expect(auth?.args?["token"]?.stringValue == "stored-token")
        appState.signOut()
    }

    @Test("the device's addresses are read on every connect, and not on events or on opening a player")
    func thisDeviceFollowsReconnect() async throws {
        let server = MockServer()
        let addresses = DeviceAddresses()
        let (appState, _, home) = await connectedHome(server, deviceAddresses: addresses)
        #expect(home?.players.thisDevicePlayerId == nil)

        addresses.current = [try #require(RoutableIPAddress(MockServer.kitchenAddress))]
        server.push(
            event: "player_updated", objectId: "bedroom",
            data: WireFixtures.playerJSON(playerId: "bedroom", name: "Bedroom 2")
        )
        await waitUntil("the event arrived") {
            home?.players.players["bedroom"]?.name == "Bedroom 2"
        }
        appState.openPlayer("kitchen")
        await waitUntil("Now Playing shows") { appState.phase == .showingDashboard(.nowPlaying) }
        #expect(addresses.readCount == 1)
        #expect(home?.players.thisDevicePlayerId == nil)

        server.lastConnection?.drop()
        await waitUntil("the reconnect recognised this device") {
            home?.players.thisDevicePlayerId == "kitchen"
        }
        #expect(addresses.readCount == 2)
        #expect(appState.playerPickerEntries.map(\.playerId) == ["kitchen", "bedroom"])
        appState.signOut()
    }

    @Test("without a saved server the app starts in setup and connects nowhere")
    func noSessionWithoutServer() async throws {
        let server = MockServer()
        let (appState, _) = makeAppState(server: server, saved: false)
        #expect(appState.phase == .setup)
        #expect(appState.home == nil)
        try await Task.sleep(for: .milliseconds(100))
        #expect(server.openCount == 0)
    }

    // MARK: - Casts

    @Test("a cast replaces the home session and home comes back when it ends",
        arguments: CastEnd.allCases)
    func castReplacesHome(end: CastEnd) async {
        let server = MockServer()
        let castFails = end == .errorDismissed
        let (appState, _, home) = await connectedHome(
            server, http: castFails ? FailingHTTPGetter() : ServerInfoHTTPGetter()
        )
        let homeConnection = server.lastConnection

        appState.handleOpenURL(URL(string: Fixtures.goldenLaunchURI)!)
        #expect(appState.phase == .connecting)
        #expect(appState.home == nil)
        await waitUntil("the home connection closed") { homeConnection?.isClosed == true }

        var castConnection: MockConnection?
        if !castFails {
            await waitUntil("the cast shows") { appState.phase == .showingDashboard(.nowPlaying) }
            castConnection = server.lastConnection
            #expect(server.openCount == 2)
        }
        switch end {
        case .hidden:
            appState.router.hide()
        case .dismissed:
            appState.closeDashboard()
        case .errorDismissed:
            await waitUntil("the cast failed") {
                if case .error = appState.phase { return true }
                return false
            }
            appState.dismissToHome()
        }
        #expect(appState.phase == .home)
        #expect(!appState.router.isShowing)
        #expect(appState.home != nil && appState.home !== home)
        if let castConnection {
            await waitUntil("the cast connection closed") { castConnection.isClosed }
        }
        await waitUntil("a new home session connected") {
            appState.home?.connection == .connected && server.openCount == (castFails ? 2 : 3)
        }
        appState.signOut()
    }

    @Test("trying again closes the home session and starts a new one")
    func retryHomeReplacesSession() async {
        let server = MockServer()
        let (appState, _, home) = await connectedHome(server)
        let previous = server.lastConnection
        appState.retryHome()
        #expect(appState.home != nil && appState.home !== home)
        await waitUntil("the previous connection closed") { previous?.isClosed == true }
        await waitUntil("a new home session connected") {
            appState.home?.connection == .connected && server.openCount == 2
        }
        appState.signOut()
    }

    // MARK: - Dashboards opened from home

    @Test("opening and closing a dashboard from home keeps the session",
        arguments: [DashboardType.nowPlaying, .party, .musicQuiz])
    func openAndCloseFromHome(type: DashboardType) async {
        let server = MockServer()
        let (appState, _, home) = await connectedHome(server)

        switch type {
        case .nowPlaying: appState.openPlayer("kitchen")
        case .party: appState.openParty()
        case .musicQuiz: appState.openMusicQuiz()
        }
        await waitUntil("the dashboard shows") { appState.phase == .showingDashboard(type) }
        #expect(appState.openDashboardType == type)
        #expect(appState.home === home)
        #expect(!appState.router.isShowing)
        if type == .nowPlaying {
            #expect(appState.nowPlaying?.playerId == "kitchen")
            #expect(appState.nowPlaying?.hasSnapshot == true)
        }

        appState.closeDashboard()
        #expect(appState.phase == .home)
        #expect(appState.openDashboardType == nil)
        #expect(appState.home === home)
        #expect(appState.playerPicker === home?.players)
        #expect(home?.lastOpened != nil)
        #expect(server.openCount == 1)
        appState.signOut()
    }

    @Test(
        "Now Playing counts from the server's measurement, on the server's clock when it has one",
        arguments: [nil, 600.0] as [TimeInterval?]
    )
    func nowPlayingFollowsServerClock(clockAhead: TimeInterval?) async {
        let server = MockServer()
        server.clockAhead = clockAhead
        // Measured 5 s ago on the server's clock (the device's without `time`).
        let measured = Date().timeIntervalSince1970 + (clockAhead ?? 0) - 5
        server.queueMeasuredAt = measured
        let (appState, _, _) = await connectedHome(server)
        // The second probe goes out once the first was answered.
        await waitUntil("the clock has an estimate") { server.count(of: "time") > 1 }
        appState.openPlayer("kitchen")
        await waitUntil("Now Playing has its snapshot") { appState.nowPlaying?.hasSnapshot == true }
        let now = Date()
        let position = appState.nowPlaying?.anchor?.elapsed(at: now) ?? 0
        // The queue reports 42.5 s at `measured`.
        let expected = 42.5 + now.timeIntervalSince1970 + (clockAhead ?? 0) - measured
        #expect(abs(position - expected) < 0.5)
        appState.signOut()
    }

    @Test("switching players in Now Playing moves the home focus to the player shown")
    func switchingPlayerMovesFocus() async {
        let server = MockServer()
        let (appState, _, home) = await connectedHome(server)
        appState.openPlayer("kitchen")
        await waitUntil("Now Playing shows") { appState.phase == .showingDashboard(.nowPlaying) }
        #expect(home?.lastOpened == .player("kitchen"))

        appState.selectPlayer("bedroom")
        #expect(home?.lastOpened == .player("bedroom"))
        appState.signOut()
    }

    @Test("an open that a later open replaced never shows")
    func laterOpenWins() async {
        let server = MockServer()
        server.partyPlayer = "kitchen"
        let (appState, _, _) = await connectedHome(server)
        server.holdsPlayers = true
        appState.openPlayer("kitchen")
        await waitUntil("the player's snapshot waits") { server.heldCount == 1 }
        appState.openParty()
        await waitUntil("the party's snapshot waits") { server.heldCount == 2 }

        server.holdsPlayers = false
        server.releaseHeldReply()
        server.releaseHeldReply()
        await waitUntil("the party shows") { appState.phase == .showingDashboard(.party) }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(appState.phase == .showingDashboard(.party))
        #expect(appState.openDashboardType == .party)
        #expect(appState.nowPlaying == nil)
        appState.signOut()
    }

    @Test("pressing a tile twice shows its dashboard once, when the last press's snapshot is in")
    func doublePressShowsOnce() async {
        let server = MockServer()
        server.partyPlayer = "kitchen"
        let (appState, _, _) = await connectedHome(server)
        server.holdsPlayers = true
        appState.openParty()
        await waitUntil("the first snapshot waits") { server.heldCount == 1 }
        appState.openParty()
        await waitUntil("the second snapshot waits") { server.heldCount == 2 }

        server.releaseHeldReply()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(appState.phase == .home)
        server.holdsPlayers = false
        server.releaseHeldReply()
        await waitUntil("the party shows") { appState.phase == .showingDashboard(.party) }
        appState.signOut()
    }

    @Test("Music Quiz opened from home waits for the next game when one is removed")
    func quizFromHomeWaitsForNextGame() async {
        let server = MockServer()
        server.quizState = WireFixtures.quizPublicStateJSON(phase: "answering")
        let (appState, _, _) = await connectedHome(server)
        appState.openMusicQuiz()
        await waitUntil("the game shows") { appState.phase == .showingDashboard(.musicQuiz) }
        #expect(appState.musicQuiz?.state != nil)

        server.lastConnection?.push(WireFixtures.quizGameRemovedEventJSON())
        await waitUntil("the game is gone") { appState.musicQuiz?.state == nil }
        #expect(appState.phase == .showingDashboard(.musicQuiz))
        #expect(appState.musicQuiz?.phase == .unknown)

        server.lastConnection?.push(WireFixtures.quizGameUpdatedEventJSON(phase: "lobby"))
        await waitUntil("the new game shows") { appState.musicQuiz?.state != nil }
        #expect(appState.phase == .showingDashboard(.musicQuiz))
        appState.signOut()
    }

    @Test("a dashboard opened from home keeps the screen awake only while it is live",
        arguments: [DashboardType.nowPlaying, .party, .musicQuiz])
    func fromHomeAwakeWhileLive(type: DashboardType) async {
        let server = MockServer()
        server.partyPlayer = "kitchen"
        server.quizState = WireFixtures.quizPublicStateJSON(phase: "answering")
        let idleTimer = IdleTimerRecorder()
        let (appState, _, _) = await connectedHome(server, idleTimer: idleTimer)
        let pushLive = { (live: Bool) in
            if type == .musicQuiz {
                server.lastConnection?.push(
                    live
                        ? WireFixtures.quizGameUpdatedEventJSON(phase: "lobby")
                        : WireFixtures.quizGameRemovedEventJSON()
                )
            } else {
                server.push(
                    event: "queue_updated", objectId: "kitchen",
                    data: WireFixtures.playerQueueJSON(
                        queueId: "kitchen", state: live ? "playing" : "paused"
                    )
                )
            }
        }

        switch type {
        case .nowPlaying: appState.openPlayer("kitchen")
        case .party: appState.openParty()
        case .musicQuiz: appState.openMusicQuiz()
        }
        await waitUntil("the dashboard shows") { appState.phase == .showingDashboard(type) }
        #expect(idleTimer.isDisabled)
        pushLive(false)
        await waitUntil("the screen may sleep") { !idleTimer.isDisabled }
        pushLive(true)
        await waitUntil("the screen stays awake") { idleTimer.isDisabled }
        #expect(appState.phase == .showingDashboard(type))

        appState.closeDashboard()
        #expect(!idleTimer.isDisabled)
        appState.signOut()
    }

    @Test("a stopped player keeps its item, lets the screen sleep and plays again on Play")
    func stoppedPlayerPlaysAgain() async throws {
        let server = MockServer()
        let idleTimer = IdleTimerRecorder()
        let (appState, _, _) = await connectedHome(server, idleTimer: idleTimer)
        appState.openPlayer("kitchen")
        await waitUntil("the player shows") { appState.nowPlaying?.hasSnapshot == true }
        let queueSource = WireFixtures.playerSourceJSON(
            id: "kitchen", name: "Music Assistant Queue"
        )
        server.push(
            event: "player_updated", objectId: "kitchen",
            data: WireFixtures.playerJSON(
                playerId: "kitchen", state: "idle", name: "Kitchen",
                sourceList: "[\(queueSource)]"
            )
        )
        server.push(
            event: "queue_updated", objectId: "kitchen",
            data: WireFixtures.playerQueueJSON(queueId: "kitchen", state: "idle")
        )
        await waitUntil("the screen may sleep") { !idleTimer.isDisabled }
        let model = try #require(appState.nowPlaying)
        #expect(model.presentation.kind == .playing)
        #expect(model.presentation.playbackState == .idle)
        #expect(model.controls.centerControl(playbackState: .idle)?.action == .playPause)

        appState.sendTransport(.playPause)
        #expect(model.presentation.playbackState == .playing)
        await waitUntil("play_pause is sent") { server.count(of: "players/cmd/play_pause") == 1 }
        appState.signOut()
    }

    @Test("a player opened while home is down keeps the screen awake once the reconnect fills it")
    func openWhileDownAwakeAfterSnapshot() async {
        let server = MockServer()
        let idleTimer = IdleTimerRecorder()
        let (appState, _, _) = await connectedHome(server, idleTimer: idleTimer)
        server.lastConnection?.drop()
        await waitUntil("home is reconnecting") { appState.home?.connection == .reconnecting }

        appState.openPlayer("kitchen")
        #expect(appState.phase == .showingDashboard(.nowPlaying))
        #expect(!idleTimer.isDisabled)
        // The mock server sends no events, so only the snapshot can wake the screen.
        await waitUntil("the reconnect's snapshot is in") {
            appState.nowPlaying?.hasSnapshot == true
        }
        #expect(idleTimer.isDisabled)
        appState.signOut()
    }

    @Test("Party opened from home loads its queue, and again when the party queue changes")
    func partyFromHomeSyncs() async {
        let server = MockServer()
        server.partyPlayer = "kitchen"
        let (appState, _, _) = await connectedHome(server)
        appState.openParty()
        await waitUntil("the party shows") { appState.phase == .showingDashboard(.party) }
        let loads = server.count(of: "player_queues/items")
        #expect(loads >= 1)

        server.push(
            event: "queue_updated", objectId: "kitchen",
            data: WireFixtures.playerQueueJSON(queueId: "kitchen")
        )
        await waitUntil("the queue is loaded again") {
            server.count(of: "player_queues/items") > loads
        }
        appState.signOut()
    }

    @Test("Play/Pause on the Party dashboard pauses the party player")
    func partyPlayPause() async throws {
        let server = MockServer()
        server.partyPlayer = "kitchen"
        let (appState, _, _) = await connectedHome(server)
        appState.openParty()
        await waitUntil("the party player shows") {
            appState.partyDashboard?.playback?.hasSnapshot == true
        }
        let playback = try #require(appState.partyDashboard?.playback)
        #expect(playback.presentation.playbackState == .playing)

        appState.sendPartyPlayPause()
        #expect(playback.presentation.playbackState == .paused)
        await waitUntil("play_pause is sent") {
            server.players(of: "players/cmd/play_pause") == ["kitchen"]
        }
        appState.signOut()
    }

    @Test("a cast keeps the screen awake while it shows")
    func castAwake() async {
        let server = MockServer()
        let idleTimer = IdleTimerRecorder()
        let (appState, _, _) = await connectedHome(
            server, http: ServerInfoHTTPGetter(), idleTimer: idleTimer
        )
        appState.handleOpenURL(URL(string: Fixtures.goldenLaunchURI)!)
        await waitUntil("the cast shows") { appState.phase == .showingDashboard(.nowPlaying) }
        // The cast's player is not playing, yet a cast keeps the screen awake.
        #expect(appState.nowPlaying?.presentation.kind == .nothingPlaying)
        #expect(idleTimer.isDisabled)
        appState.router.hide()
        #expect(!idleTimer.isDisabled)
        appState.signOut()
    }

    @Test("a cast of the quiz waits for the next game when one is removed")
    func quizCastWaitsForNextGame() async {
        let server = MockServer()
        server.quizState = WireFixtures.quizPublicStateJSON(phase: "answering")
        server.dashboardSessions = """
            [{"dashboard_id":"airplay_ap1234567890ab","name":"Apple TV",\
            "dashboard":"music_quiz","player_id":null}]
            """
        let (appState, _, _) = await connectedHome(server, http: ServerInfoHTTPGetter())
        appState.handleOpenURL(URL(string: Fixtures.musicQuizLaunchURI)!)
        await waitUntil("the cast shows") { appState.phase == .showingDashboard(.musicQuiz) }
        #expect(appState.musicQuiz?.screen == .answering)
        #expect(appState.router.sessionTrackingAvailable == true)
        let castConnection = server.lastConnection

        castConnection?.push(WireFixtures.quizGameRemovedEventJSON())
        await waitUntil("the game is gone") { appState.musicQuiz?.state == nil }
        #expect(appState.phase == .showingDashboard(.musicQuiz))
        #expect(appState.router.isShowing)
        #expect(appState.home == nil)
        #expect(appState.musicQuiz?.screen == .waiting)

        castConnection?.push(WireFixtures.quizGameUpdatedEventJSON(phase: "lobby"))
        await waitUntil("the new game shows") { appState.musicQuiz?.screen == .lobby }
        #expect(appState.phase == .showingDashboard(.musicQuiz))
        #expect(castConnection?.isClosed == false)
        appState.signOut()
    }

    @Test("the player list stays live while a dashboard is open")
    func playerListLiveBehindDashboard() async {
        let server = MockServer()
        let (appState, _, home) = await connectedHome(server)
        appState.openParty()
        await waitUntil("the party shows") { appState.phase == .showingDashboard(.party) }
        server.push(
            event: "player_added",
            data: WireFixtures.playerJSON(playerId: "attic", name: "Attic")
        )
        await waitUntil("the new player is listed") {
            home?.playerEntries.contains { $0.playerId == "attic" } == true
        }
        appState.signOut()
    }

    // MARK: - Search

    /// The search screen of a connected home with the results for "song".
    private func searchedHome(
        _ server: MockServer
    ) async throws -> (AppState, HomeModel, [SearchShelf]) {
        let (appState, _, home) = await connectedHome(server)
        appState.openSearch()
        let search = try #require(home?.search)
        search.text = "song"
        await waitUntil("the search is answered") { search.state != .searching }
        guard case .results(let shelves) = search.state else {
            throw MAClientError.notConnected
        }
        return (appState, try #require(home), shelves)
    }

    @Test("a result plays on the chosen player, and leaving its Now Playing shows the results again")
    func playSearchResult() async throws {
        let server = MockServer()
        let (appState, home, shelves) = try await searchedHome(server)
        #expect(appState.searchPlayer?.playerId == "kitchen")
        appState.chooseSearchPlayer("bedroom")
        let item = try #require(shelves.first?.items.first)

        appState.playSearchResult(item)
        #expect(home.search.starting == item)
        await waitUntil("Now Playing shows") { appState.phase == .showingDashboard(.nowPlaying) }
        #expect(
            server.arguments(of: "player_queues/play_media")
                == [["queue_id": .string("bedroom"), "media": .string("spotify--inst1://track/tr1")]]
        )
        #expect(appState.nowPlaying?.playerId == "bedroom")
        #expect(home.lastOpened == .player("bedroom"))
        await waitUntil("the card no longer starts") { home.search.starting == nil }
        #expect(home.search.failedToStart == nil)

        appState.selectPlayer("kitchen")
        appState.closeDashboard()
        #expect(appState.phase == .home)
        #expect(appState.home === home)
        #expect(home.path == [.search])
        #expect(home.search.text == "song")
        #expect(home.search.state == .results(shelves))
        #expect(home.search.lastStarted == item.uri)
        #expect(appState.searchPlayer?.playerId == "bedroom")
        #expect(server.count(of: "music/search") == 1)
        appState.signOut()
    }

    @Test("a player opened from a search stays the player for the next result")
    func searchPlayerStaysAfterPlaying() async throws {
        let server = MockServer()
        let (appState, home, shelves) = try await searchedHome(server)
        #expect(appState.searchPlayer?.playerId == "kitchen")
        appState.playSearchResult(try #require(shelves.first?.items.first))
        await waitUntil("Now Playing shows") { appState.phase == .showingDashboard(.nowPlaying) }
        appState.selectPlayer("bedroom")
        #expect(home.lastOpened == .player("bedroom"))
        await waitUntil("the bedroom's snapshot is in") {
            appState.nowPlaying?.hasSnapshot == true
        }
        appState.closeDashboard()
        // No longer playing, so only having been opened last keeps it.
        server.push(
            event: "queue_updated", objectId: "kitchen",
            data: WireFixtures.playerQueueJSON(queueId: "kitchen", state: "paused")
        )
        server.push(
            event: "player_updated", objectId: "bedroom",
            data: WireFixtures.playerJSON(playerId: "bedroom", state: "playing", name: "Bedroom")
        )
        await waitUntil("the bedroom plays") {
            home.playerEntries.first?.playbackState == .playing
        }
        #expect(appState.searchPlayer?.playerId == "kitchen")
        appState.signOut()
    }

    @Test("a result the server cannot play keeps the search screen and says so on its card")
    func searchResultFailsToPlay() async throws {
        let server = MockServer()
        server.refusesPlay = true
        let (appState, home, shelves) = try await searchedHome(server)
        let item = try #require(shelves.first?.items.first)
        appState.playSearchResult(item)
        await waitUntil("the failure shows") { home.search.failedToStart == item }
        #expect(home.search.starting == nil)
        #expect(appState.phase == .home)
        #expect(home.path == [.search])
        #expect(home.search.state == .results(shelves))

        appState.chooseSearchPlayer("bedroom")
        #expect(home.search.failedToStart == nil)
        appState.signOut()
    }

    @Test("a result that starts after the user left the search screen opens nothing")
    func leaveSearchWhileStarting() async throws {
        let server = MockServer()
        let (appState, home, shelves) = try await searchedHome(server)
        appState.playSearchResult(try #require(shelves.first?.items.first))
        home.path = []
        await waitUntil("the play is answered") { home.search.starting == nil }
        #expect(server.count(of: "player_queues/play_media") == 1)
        #expect(appState.phase == .home)
        #expect(appState.nowPlaying == nil)
        appState.signOut()
    }

    @Test("a result clicked while another one is still starting takes its place")
    func laterSearchResultWins() async throws {
        let server = MockServer()
        let (appState, home, shelves) = try await searchedHome(server)
        let items = try #require(shelves.first?.items)
        server.holdsPlay = true
        server.refusesPlay = true
        appState.playSearchResult(items[0])
        await waitUntil("the first start waits") { server.heldCount == 1 }
        server.refusesPlay = false
        // A second click on the card that is starting sends nothing.
        appState.playSearchResult(items[0])
        appState.playSearchResult(items[1])
        await waitUntil("the second start waits") { server.heldCount == 2 }
        #expect(server.count(of: "player_queues/play_media") == 2)
        #expect(home.search.starting == items[1])

        // The first start fails late: that is no longer the user's business.
        server.releaseHeldReply()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(home.search.starting == items[1])
        #expect(home.search.failedToStart == nil)
        server.releaseHeldReply()
        await waitUntil("Now Playing shows") { appState.phase == .showingDashboard(.nowPlaying) }
        await waitUntil("the card no longer starts") { home.search.starting == nil }
        appState.signOut()
    }

    @Test("a result whose Now Playing still loads when search is left opens nothing")
    func leaveSearchWhileOpening() async throws {
        let server = MockServer()
        let (appState, home, shelves) = try await searchedHome(server)
        server.holdsPlayers = true
        appState.playSearchResult(try #require(shelves.first?.items.first))
        await waitUntil("the snapshot waits") { server.heldCount == 1 }
        home.path = []
        server.holdsPlayers = false
        server.releaseHeldReply()
        await waitUntil("the card no longer starts") { home.search.starting == nil }
        #expect(appState.phase == .home)
        appState.signOut()
    }

    @Test("a result that starts after search was left and opened again opens nothing")
    func reopenSearchWhileStarting() async throws {
        let server = MockServer()
        let (appState, home, shelves) = try await searchedHome(server)
        let item = try #require(shelves.first?.items.first)
        server.holdsPlay = true
        appState.playSearchResult(item)
        await waitUntil("the start waits") { server.heldCount == 1 }
        home.path = []
        appState.openSearch()
        #expect(home.search.starting == nil)

        server.releaseHeldReply()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(appState.phase == .home)
        #expect(appState.nowPlaying == nil)
        // The new visit starts a result of its own.
        appState.playSearchResult(item)
        #expect(home.search.starting == item)
        await waitUntil("the next start waits") { server.heldCount == 1 }
        server.releaseHeldReply()
        await waitUntil("Now Playing shows") { appState.phase == .showingDashboard(.nowPlaying) }
        appState.signOut()
    }

    @Test("choosing another player lets go of a result that is still starting")
    func choosePlayerWhileStarting() async throws {
        let server = MockServer()
        let (appState, home, shelves) = try await searchedHome(server)
        let item = try #require(shelves.first?.items.first)
        server.holdsPlay = true
        appState.playSearchResult(item)
        await waitUntil("the start waits") { server.heldCount == 1 }
        appState.chooseSearchPlayer("kitchen")
        #expect(home.search.starting == item)
        appState.chooseSearchPlayer("bedroom")
        #expect(home.search.starting == nil)

        server.releaseHeldReply()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(appState.phase == .home)
        #expect(appState.nowPlaying == nil)
        #expect(home.search.failedToStart == nil)
        appState.signOut()
    }

    @Test("the chosen player for search results survives a cast and ends with signing out")
    func searchPlayerChoiceHolds() async {
        let server = MockServer()
        let (appState, _, home) = await connectedHome(server, http: ServerInfoHTTPGetter())
        #expect(appState.searchPlayer?.playerId == "kitchen")
        appState.chooseSearchPlayer("bedroom")
        appState.handleOpenURL(URL(string: Fixtures.goldenLaunchURI)!)
        await waitUntil("the cast shows") { appState.phase == .showingDashboard(.nowPlaying) }
        #expect(appState.searchPlayer == nil)
        appState.router.hide()
        await waitUntil("home has its players") { appState.home?.players.hasSnapshot == true }
        #expect(appState.home !== home)
        #expect(appState.searchPlayer?.playerId == "bedroom")

        appState.signOut()
        await appState.selectServer(origins: [URL(string: "http://192.0.2.10:8095")!])
        await appState.login(username: "alex", password: MockServer.password)
        await waitUntil("home has its players") { appState.home?.players.hasSnapshot == true }
        #expect(appState.searchPlayer?.playerId == "kitchen")
        appState.signOut()
    }

    @Test("opening search again starts with an empty text")
    func searchOpensEmpty() async throws {
        let (appState, home, _) = try await searchedHome(MockServer())
        home.path = []
        appState.openSearch()
        #expect(home.path == [.search])
        #expect(home.search.text.isEmpty)
        #expect(home.search.state == .idle)
        appState.signOut()
    }

    @Test("a guest can neither open search nor play a result")
    func guestCannotSearch() async throws {
        let server = MockServer()
        server.role = "guest"
        let (appState, _, home) = await connectedHome(server)
        appState.openSearch()
        #expect(home?.path == [])
        let item = SearchItem(MediaItemRef(name: "Song", uri: "library://track/1"), kind: .tracks)
        appState.playSearchResult(try #require(item))
        #expect(home?.search.starting == nil)
        appState.signOut()
    }

    // MARK: - Signing in and out

    @Test("signing in saves the server and starts home")
    func signIn() async {
        let server = MockServer()
        let (appState, tokens) = makeAppState(
            server: server, saved: false, http: ServerInfoHTTPGetter()
        )
        await appState.selectServer(origins: [URL(string: "http://192.0.2.10:8095")!])
        await appState.login(username: "alex", password: MockServer.password)
        #expect(appState.setupError == nil)
        #expect(appState.configuredServer?.serverId == Self.serverId)
        #expect(tokens.token(forServer: Self.serverId) == "session-token")
        #expect(appState.phase == .home)
        await waitUntil("home is connected") { appState.home?.connection == .connected }
        appState.signOut()
    }

    @Test("a wrong password shows the server's reason and stays in setup")
    func signInWrongPassword() async {
        let server = MockServer()
        let (appState, tokens) = makeAppState(
            server: server, saved: false, http: ServerInfoHTTPGetter()
        )
        await appState.selectServer(origins: [URL(string: "http://192.0.2.10:8095")!])
        await appState.login(username: "alex", password: "wrong")
        #expect(appState.setupError == "Invalid username or password")
        #expect(appState.phase == .setup)
        #expect(appState.pendingServer != nil)
        #expect(appState.configuredServer == nil)
        #expect(tokens.token(forServer: Self.serverId) == nil)
    }

    @Test("a token the server refuses sends the app to setup to sign in again")
    func refusedToken() async {
        let server = MockServer()
        server.refusesToken = true
        let (appState, tokens) = makeAppState(server: server)
        await waitUntil("setup shows") { appState.phase == .setup }
        #expect(appState.home == nil)
        #expect(appState.configuredServer == nil)
        #expect(tokens.token(forServer: Self.serverId) == nil)
        #expect(appState.setupError?.contains("sign in again") == true)
    }

    @Test("another server at the saved address keeps the sign-in and reads as a refused sign-in")
    func otherServerKeepsSignIn() async {
        let server = MockServer()
        server.greeting = WireFixtures.serverInfoJSON.replacingOccurrences(
            of: Self.serverId, with: "0123456789abcdef"
        )
        let (appState, tokens) = makeAppState(server: server)
        await waitUntil("home reads a refused sign-in") {
            appState.home?.connection == .signInFailed
        }
        #expect(appState.phase == .home)
        #expect(appState.configuredServer?.serverId == Self.serverId)
        #expect(tokens.token(forServer: Self.serverId) == "stored-token")

        server.greeting = WireFixtures.serverInfoJSON
        appState.retryHome()
        await waitUntil("home is connected") { appState.home?.connection == .connected }
        appState.signOut()
    }

    @Test("signing out forgets the server and its token and ends the session")
    func signOut() async throws {
        let server = MockServer()
        let (appState, tokens, _) = await connectedHome(server)
        appState.signOut()
        #expect(appState.phase == .setup)
        #expect(appState.home == nil)
        #expect(appState.playerPicker == nil)
        #expect(appState.configuredServer == nil)
        #expect(tokens.token(forServer: Self.serverId) == nil)
        try await Task.sleep(for: .milliseconds(100))
        #expect(server.openCount == 1)
    }

    @Test("a saved server this app cannot work with shows the unsupported state with sign out",
        arguments: [
            (
                #""schema_version":38"#, #""schema_version":20"#,
                "The Music Assistant server is too old for this app; please update it"
            ),
            (
                #""min_supported_schema_version":28"#, #""min_supported_schema_version":99"#,
                "This app is too old for the Music Assistant server; please update it"
            ),
        ])
    func incompatibleServer(field: String, value: String, reason: String) async {
        let server = MockServer()
        server.greeting = WireFixtures.serverInfoJSON.replacingOccurrences(of: field, with: value)
        let (appState, _) = makeAppState(server: server)
        await waitUntil("the unsupported state shows") {
            appState.phase == .unsupported(reason: reason, savedServer: true)
        }
        #expect(appState.home == nil)
        await waitUntil("the connection closed") { server.lastConnection?.isClosed == true }
    }

    @Test("a cast to a server this app cannot work with leaves the saved server alone")
    func incompatibleCast() async {
        let server = MockServer()
        let tooOld = WireFixtures.serverInfoJSON.replacingOccurrences(
            of: #""schema_version":38"#, with: #""schema_version":20"#
        )
        let (appState, tokens, _) = await connectedHome(
            server, http: ServerInfoHTTPGetter(json: tooOld)
        )
        appState.handleOpenURL(URL(string: Fixtures.goldenLaunchURI)!)
        await waitUntil("the unsupported state shows") {
            appState.phase == .unsupported(
                reason: "The Music Assistant server is too old for this app; please update it",
                savedServer: false
            )
        }
        #expect(appState.configuredServer?.serverId == Self.serverId)
        #expect(tokens.token(forServer: Self.serverId) == "stored-token")

        appState.dismissToHome()
        await waitUntil("home is connected") { appState.home?.connection == .connected }
        appState.signOut()
    }

    // MARK: - Features and role

    @Test("the Party and Music Quiz tiles follow the server's providers")
    func tilesFollowProviders() async {
        let server = MockServer()
        server.providers = ["party", "spotify"]
        let (appState, _, home) = await connectedHome(server)
        #expect(home?.hasParty == true)
        #expect(home?.hasMusicQuiz == false)

        server.push(
            event: "providers_updated", data: WireFixtures.providersJSON(domains: ["music_quiz"])
        )
        await waitUntil("the event's providers apply") {
            home?.hasMusicQuiz == true && home?.hasParty == false
        }
        appState.signOut()
    }

    @Test("player controls follow the signed-in user's role",
        arguments: [("user", true), ("admin", true), ("guest", false)])
    func controlsFollowRole(role: String, canControl: Bool) async {
        let server = MockServer()
        server.role = role
        let (appState, _, _) = await connectedHome(server)
        #expect(appState.canControlPlayers == canControl)
        appState.signOut()
    }
}

/// A probe HTTP getter that answers with the given server info.
private struct ServerInfoHTTPGetter: HTTPGetting {
    var json = WireFixtures.serverInfoJSON

    func get(_ url: URL) async throws -> Data {
        Data(json.utf8)
    }
}
