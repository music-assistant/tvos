import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

/// A probe HTTP getter that always fails, so routing tests never touch the LAN:
/// the identity probe throws and the connect path is never reached.
private struct FailingHTTPGetter: HTTPGetting {
    func get(_ url: URL) async throws -> Data {
        throw MAServerProbeError.invalidResponse
    }
}

@MainActor
@Suite("Party/Quiz routing")
struct PartyQuizRoutingTests {
    private func intent(_ uri: String) -> LaunchIntent {
        guard let url = URL(string: uri), case .show(let intent) = LaunchIntentParser.parse(url)
        else { fatalError("URI must parse: \(uri)") }
        return intent
    }

    private func makeAppState() -> AppState {
        AppState(
            tokenStore: InMemoryTokenStore(),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
            identityProbe: ServerIdentityProbe(http: FailingHTTPGetter())
        )
    }

    private func quizEvent(_ phase: String) -> EventMessage {
        guard case .event(let event) = IncomingMessage.parse(
            WireFixtures.quizGameUpdatedEventJSON(phase: phase)
        ) else { fatalError("fixture must parse") }
        return event
    }

    // MARK: - Router pass-through

    @Test("the router routes party and music_quiz intents to show (not unsupported)")
    func routerRoutesNewTypes() {
        let spy = RouterSpy()
        let router = DashboardRouter(delegate: spy)

        router.handleParseResult(.show(intent(Fixtures.partyLaunchURI)))
        #expect(router.activeType == .party)
        guard case .show(_, let partyType, _) = spy.effects.last else {
            Issue.record("expected a show effect for party")
            return
        }
        #expect(partyType == .party)

        router.reset()
        router.handleParseResult(.show(intent(Fixtures.musicQuizLaunchURI)))
        #expect(router.activeType == .musicQuiz)
        guard case .show(_, let quizType, _) = spy.effects.last else {
            Issue.record("expected a show effect for music_quiz")
            return
        }
        #expect(quizType == .musicQuiz)
        // Neither type produced an unsupported effect.
        #expect(!spy.effects.contains { if case .unsupported = $0 { return true } else { return false } })
    }

    // MARK: - AppState routing

    @Test("showing a party dashboard creates the party model and connects")
    func partyShowCreatesModel() {
        let appState = makeAppState()
        appState.routerShowDashboard(intent(Fixtures.partyLaunchURI), generation: UUID())
        #expect(appState.phase == .connecting)
        #expect(appState.partyDashboard != nil)
        #expect(appState.nowPlaying == nil)
        #expect(appState.musicQuiz == nil)
    }

    @Test("showing a music_quiz dashboard creates the quiz model and connects")
    func quizShowCreatesModel() {
        let appState = makeAppState()
        appState.routerShowDashboard(intent(Fixtures.musicQuizLaunchURI), generation: UUID())
        #expect(appState.phase == .connecting)
        #expect(appState.musicQuiz != nil)
        #expect(appState.nowPlaying == nil)
        #expect(appState.partyDashboard == nil)
    }

    @Test("now_playing still routes to its model (regression)")
    func nowPlayingStillRoutes() {
        let appState = makeAppState()
        appState.routerShowDashboard(intent(Fixtures.goldenLaunchURI), generation: UUID())
        #expect(appState.phase == .connecting)
        #expect(appState.nowPlaying?.playerId == "ap1234567890ab")
        #expect(appState.partyDashboard == nil)
        #expect(appState.musicQuiz == nil)
    }

    @Test("a warm switch to another dashboard discards the previous state")
    func warmSwitchDiscardsPriorState() {
        let appState = makeAppState()
        // Show the quiz and build up some live state.
        appState.routerShowDashboard(intent(Fixtures.musicQuizLaunchURI), generation: UUID())
        let quiz = appState.musicQuiz
        quiz?.applyInitialState(info: nil)
        appState.applyServerEvent(quizEvent("answering"))
        #expect(quiz?.state != nil)

        // Switch to the party dashboard: the quiz model and its state are dropped.
        appState.routerShowDashboard(intent(Fixtures.partyLaunchURI), generation: UUID())
        #expect(appState.musicQuiz == nil)
        #expect(appState.partyDashboard != nil)
    }
}
