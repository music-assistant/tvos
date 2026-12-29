import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
@Suite("Signing in with a code")
struct CodeSignInTests {
    private static let serverId = "3aeb2810c1b34a52"
    private static let origin = URL(string: "http://192.0.2.10:8095")!

    private let server = MockServer()
    private let tokens = InMemoryTokenStore()

    init() {
        server.deviceStart = .code
    }

    /// The app at the sign-in step of a server with the given schema version.
    private func signInStep(schema: Int = AppSchema.deviceSignIn) async -> AppState {
        let info = WireFixtures.serverInfoJSON.replacingOccurrences(
            of: #""schema_version":38"#, with: #""schema_version":\#(schema)"#
        )
        let appState = AppState(
            tokenStore: tokens,
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
            identityProbe: ServerIdentityProbe(
                http: SchemeHTTPGetter(https: .refuse, http: .answer(info))
            ),
            transport: server
        )
        await appState.selectServer(origins: [Self.origin])
        return appState
    }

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

    // MARK: - What the sign-in step offers

    @Test("a code is offered by a server that has this sign-in, else the password form",
        arguments: [(146, SignInMethod.password), (147, .code), (148, .code)])
    func offered(schema: Int, method: SignInMethod) async {
        let appState = await signInStep(schema: schema)
        #expect(appState.signInMethod == method)
    }

    @Test("a server that does not know the command gets the password form, without an error")
    func unknownCommand() async {
        server.deviceStart = .unknown
        let appState = await signInStep()
        await appState.signInWithCode()
        #expect(appState.signInMethod == .password)
        #expect(appState.setupError == nil)
        #expect(appState.pendingServer != nil)
        #expect(server.lastConnection?.isClosed == true)
    }

    @Test("the password form takes the place of the code and signs in")
    func passwordInstead() async {
        let appState = await signInStep()
        let signIn = Task { await appState.signInWithCode() }
        await waitUntil("the code shows") { appState.deviceSignIn != nil }
        appState.usePassword()
        signIn.cancel()
        await signIn.value
        #expect(appState.signInMethod == .password)
        #expect(appState.deviceSignIn == nil)
        await appState.login(username: "alex", password: MockServer.password)
        #expect(appState.phase == .home)
        appState.signOut()
    }

    @Test("Back on the password form returns to the code the user came from")
    func backToCode() async {
        let appState = await signInStep()
        appState.usePassword()
        await appState.login(username: "alex", password: "wrong")
        #expect(appState.setupError != nil)
        appState.leavePasswordForm()
        #expect(appState.signInMethod == .code)
        #expect(appState.pendingServer != nil)
        #expect(appState.setupError == nil)
    }

    @Test("Back on the password form waits for a sign-in that is running")
    func backWhileSigningIn() async {
        let appState = await signInStep()
        appState.usePassword()
        appState.setupBusy = true
        appState.leavePasswordForm()
        #expect(appState.signInMethod == .password)
        appState.setupBusy = false
        appState.leavePasswordForm()
        #expect(appState.signInMethod == .code)
    }

    @Test("Back on the password form of an older server returns to the servers")
    func backOnOlderServer() async {
        let appState = await signInStep(schema: 145)
        appState.leavePasswordForm()
        #expect(appState.pendingServer == nil)
    }

    @Test("Back on the password form returns to the servers when the server does not know the command")
    func backAfterUnknownCommand() async {
        server.deviceStart = .unknown
        let appState = await signInStep()
        await appState.signInWithCode()
        appState.leavePasswordForm()
        #expect(appState.pendingServer == nil)
    }

    // MARK: - Outcomes

    @Test("an approved code saves the server and starts home")
    func approved() async {
        let appState = await signInStep()
        let signIn = Task { await appState.signInWithCode() }
        await waitUntil("the code shows") { appState.deviceSignIn?.userCode == "CODE0001" }
        #expect(appState.phase == .setup)
        server.deviceStatus = "approved"
        await signIn.value
        #expect(appState.phase == .home)
        #expect(appState.configuredServer?.serverId == Self.serverId)
        #expect(appState.configuredServer?.origin == Self.origin)
        #expect(tokens.token(forServer: Self.serverId) == "session-token")
        #expect(appState.pendingServer == nil)
        #expect(appState.deviceSignIn == nil)
        #expect(
            server.arguments(of: "auth/device/start")
                == [["device_name": .string(AppState.deviceName())]]
        )
        await waitUntil("home is connected") { appState.home?.connection == .connected }
        appState.signOut()
    }

    @Test("a denied code shows the server's reason with a new code, until that is approved")
    func denied() async {
        let appState = await signInStep()
        let signIn = Task { await appState.signInWithCode() }
        await waitUntil("the code shows") { appState.deviceSignIn != nil }
        server.deviceStatus = "denied"
        await waitUntil("a new code shows") { appState.deviceSignIn?.userCode == "CODE0002" }
        #expect(appState.setupError == "The sign-in was denied")
        #expect(appState.phase == .setup)
        server.deviceStatus = "approved"
        await signIn.value
        #expect(appState.phase == .home)
        #expect(appState.setupError == nil)
        appState.signOut()
    }

    @Test("an expired code is followed by a new one without a message")
    func expired() async {
        let appState = await signInStep()
        let signIn = Task { await appState.signInWithCode() }
        await waitUntil("the code shows") { appState.deviceSignIn != nil }
        server.deviceStatus = "expired"
        await waitUntil("a new code shows") { appState.deviceSignIn?.userCode == "CODE0002" }
        #expect(appState.setupError == nil)
        signIn.cancel()
        await signIn.value
    }

    // MARK: - Problems

    @Test("a refused start shows the server's reason and can be tried again")
    func refusedStart() async {
        server.deviceStart = .refused
        let appState = await signInStep()
        await appState.signInWithCode()
        #expect(appState.setupError == "Too many sign-ins of devices are pending")
        #expect(appState.signInMethod == .code)
        #expect(appState.deviceSignIn == nil)

        server.deviceStart = .code
        let retry = Task { await appState.signInWithCode() }
        await waitUntil("a code shows") { appState.deviceSignIn != nil }
        #expect(appState.setupError == nil)
        retry.cancel()
        await retry.value
    }

    @Test("a dropped connection takes the code away and shows an error")
    func droppedConnection() async {
        let appState = await signInStep()
        let signIn = Task { await appState.signInWithCode() }
        await waitUntil("the code shows") { appState.deviceSignIn != nil }
        server.lastConnection?.drop()
        await signIn.value
        #expect(appState.setupError == "Could not connect to the server")
        #expect(appState.deviceSignIn == nil)
        #expect(appState.signInMethod == .code)
    }

    // MARK: - Leaving the screen

    @Test("a cancelled sign-in asks no more and closes its connection")
    func cancelled() async throws {
        let appState = await signInStep()
        let signIn = Task { await appState.signInWithCode() }
        await waitUntil("the outcome is asked for") { server.count(of: "auth/device/poll") > 0 }
        signIn.cancel()
        await signIn.value
        let asked = server.count(of: "auth/device/poll")
        #expect(server.lastConnection?.isClosed == true)
        server.deviceStatus = "approved"
        try await Task.sleep(for: .milliseconds(100))
        #expect(server.count(of: "auth/device/poll") == asked)
        #expect(appState.phase == .setup)
        #expect(appState.setupError == nil)
    }

    @Test("a sign-in that was interrupted goes on with the code on screen")
    func resumed() async {
        let appState = await signInStep()
        let interrupted = Task { await appState.signInWithCode() }
        await waitUntil("the code shows") { appState.deviceSignIn?.userCode == "CODE0001" }
        interrupted.cancel()
        await interrupted.value
        #expect(appState.deviceSignIn?.userCode == "CODE0001")
        // approved while the app did not ask for the outcome
        server.deviceStatus = "approved"
        await appState.signInWithCode()
        #expect(appState.phase == .home)
        #expect(server.count(of: "auth/device/start") == 1)
        appState.signOut()
    }

    @Test("a code that expired while the sign-in was interrupted is followed by a new one")
    func resumedAfterExpiry() async {
        let appState = await signInStep()
        let interrupted = Task { await appState.signInWithCode() }
        await waitUntil("the code shows") { appState.deviceSignIn?.userCode == "CODE0001" }
        interrupted.cancel()
        await interrupted.value
        server.deviceStatus = "expired"
        let signIn = Task { await appState.signInWithCode() }
        await waitUntil("a new code shows") { appState.deviceSignIn?.userCode == "CODE0002" }
        #expect(appState.setupError == nil)
        signIn.cancel()
        await signIn.value
    }

    // MARK: - Texts

    @Test("the device name fits the 64 characters the server takes")
    func deviceName() {
        #expect(AppState.deviceName(for: "Den") == "Apple TV (Den)")
        let long = AppState.deviceName(for: String(repeating: "👩‍🎤", count: 40))
        #expect(long.unicodeScalars.count == 64)
    }

    @Test("the code shows in two halves")
    func groupedCode() {
        #expect(SetupView.grouped("RB4CSU66") == "RB4C-SU66")
    }
}
