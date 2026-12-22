import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
@Suite("Choosing a server address")
struct ServerSelectionTests {
    private static let https = URL(string: "https://music.example.com")!
    private static let http = URL(string: "http://music.example.com:8095")!

    private func makeAppState(
        _ http: SchemeHTTPGetter, grace: Duration = .seconds(5)
    ) -> AppState {
        AppState(
            tokenStore: InMemoryTokenStore(),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
            identityProbe: ServerIdentityProbe(http: http),
            addressProbeGrace: grace
        )
    }

    @Test("only http answers: the http address is used")
    func onlyHTTP() async {
        let appState = makeAppState(SchemeHTTPGetter(https: .refuse, http: .answer()))
        await appState.selectServer(origins: [Self.https, Self.http])
        #expect(appState.setupError == nil)
        #expect(appState.pendingOrigin == Self.http)
        #expect(appState.pendingServer != nil)
    }

    @Test("only https answers: the https address is used")
    func onlyHTTPS() async {
        let appState = makeAppState(SchemeHTTPGetter(https: .answer(), http: .refuse))
        await appState.selectServer(origins: [Self.https, Self.http])
        #expect(appState.setupError == nil)
        #expect(appState.pendingOrigin == Self.https)
    }

    @Test("both answer: https wins, also when http answers first")
    func bothAnswer() async {
        for httpsDelay in [Duration.zero, .milliseconds(50)] {
            let appState = makeAppState(
                SchemeHTTPGetter(https: .answer(after: httpsDelay), http: .answer())
            )
            await appState.selectServer(origins: [Self.https, Self.http])
            #expect(appState.pendingOrigin == Self.https)
        }
    }

    @Test("https answers first: it is used without waiting for http")
    func httpsFirst() async {
        let appState = makeAppState(
            SchemeHTTPGetter(https: .answer(), http: .hang), grace: .seconds(30)
        )
        let elapsed = await ContinuousClock().measure {
            await appState.selectServer(origins: [Self.https, Self.http])
        }
        #expect(appState.pendingOrigin == Self.https)
        #expect(elapsed < .seconds(20))
    }

    @Test("http answers and https hangs: http is used once the grace is over")
    func httpsHangs() async {
        let appState = makeAppState(
            SchemeHTTPGetter(https: .hang, http: .answer()), grace: .milliseconds(100)
        )
        let elapsed = await ContinuousClock().measure {
            await appState.selectServer(origins: [Self.https, Self.http])
        }
        #expect(appState.pendingOrigin == Self.http)
        #expect(elapsed >= .milliseconds(100))
        #expect(elapsed < .seconds(20))
    }

    @Test("no address answers: the server cannot be reached")
    func noneAnswers() async {
        let appState = makeAppState(SchemeHTTPGetter(https: .refuse, http: .refuse))
        await appState.selectServer(origins: [Self.https, Self.http])
        #expect(appState.pendingServer == nil)
        #expect(appState.pendingOrigin == nil)
        #expect(appState.setupError == "Could not reach a Music Assistant server at this address")
    }

    @Test("a single address is probed once and used")
    func singleAddress() async {
        let getter = SchemeHTTPGetter(https: .answer(), http: .answer())
        let appState = makeAppState(getter)
        await appState.selectServer(origins: [Self.http])
        #expect(appState.pendingOrigin == Self.http)
        #expect(getter.requested == [Self.http.appendingPathComponent("info")])
    }

    @Test("a compatible server is used over an incompatible one")
    func compatibleWins() async {
        let appState = makeAppState(
            SchemeHTTPGetter(https: .answer(SchemeHTTPGetter.tooOldJSON), http: .answer())
        )
        await appState.selectServer(origins: [Self.https, Self.http])
        #expect(appState.setupError == nil)
        #expect(appState.pendingOrigin == Self.http)
    }

    @Test("only an incompatible server answers: its incompatibility is shown")
    func onlyIncompatible() async {
        let appState = makeAppState(
            SchemeHTTPGetter(https: .answer(SchemeHTTPGetter.tooOldJSON), http: .refuse)
        )
        await appState.selectServer(origins: [Self.https, Self.http])
        #expect(appState.pendingServer == nil)
        #expect(appState.setupError == "This Music Assistant server is too old for this app")
    }
}

/// A probe HTTP getter that answers per URL scheme and records what was requested.
final class SchemeHTTPGetter: HTTPGetting, @unchecked Sendable {
    enum Reply {
        case answer(String = WireFixtures.serverInfoJSON, after: Duration = .zero)
        /// Fail at once, as a refused connection does.
        case refuse
        /// Never answer until cancelled, as an unresponsive address does.
        case hang
    }

    /// Server info of a server older than this app supports.
    static let tooOldJSON = WireFixtures.serverInfoJSON.replacingOccurrences(
        of: "\"schema_version\":38", with: "\"schema_version\":20"
    )

    private let replies: [String: Reply]
    private let lock = NSLock()
    private var _requested: [URL] = []

    init(https: Reply, http: Reply) {
        replies = ["https": https, "http": http]
    }

    /// The URLs requested so far.
    var requested: [URL] {
        lock.withLock { _requested }
    }

    func get(_ url: URL) async throws -> Data {
        lock.withLock { _requested.append(url) }
        switch replies[url.scheme ?? ""] ?? .refuse {
        case .answer(let json, let delay):
            try await Task.sleep(for: delay)
            return Data(json.utf8)
        case .refuse:
            throw URLError(.cannotConnectToHost)
        case .hang:
            try await Task.sleep(for: .seconds(60))
            throw URLError(.timedOut)
        }
    }
}
