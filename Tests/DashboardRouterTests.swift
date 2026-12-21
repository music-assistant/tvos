import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
final class RouterSpy: DashboardRouterDelegate {
    enum Effect: Equatable {
        case show(playerId: String?, type: DashboardType, generation: UUID)
        case adopt(type: DashboardType, playerId: String?, generation: UUID)
        case hide
        case unsupported(String)
    }

    private(set) var effects: [Effect] = []

    func routerShowDashboard(_ intent: LaunchIntent, generation: UUID) {
        effects.append(.show(playerId: intent.playerId, type: intent.type, generation: generation))
    }

    func routerAdoptSession(type: DashboardType, playerId: String?, generation: UUID) {
        effects.append(.adopt(type: type, playerId: playerId, generation: generation))
    }

    func routerHideDashboard() {
        effects.append(.hide)
    }

    func routerEnterUnsupported(reason: String) {
        effects.append(.unsupported(reason))
    }
}

@MainActor
@Suite("Dashboard session router")
struct DashboardRouterTests {
    private func makeRouter() -> (DashboardRouter, RouterSpy) {
        let spy = RouterSpy()
        let router = DashboardRouter(delegate: spy)
        return (router, spy)
    }

    private var goldenIntent: LaunchIntent {
        guard let url = URL(string: Fixtures.goldenLaunchURI),
            case .show(let intent) = LaunchIntentParser.parse(url)
        else { fatalError("golden URI must parse") }
        return intent
    }

    private func intent(replacing pairs: [(String, String)]) -> LaunchIntent {
        var uri = Fixtures.goldenLaunchURI
        for (old, new) in pairs {
            uri = uri.replacingOccurrences(of: old, with: new)
        }
        guard let url = URL(string: uri), case .show(let intent) = LaunchIntentParser.parse(url)
        else { fatalError("URI must parse") }
        return intent
    }

    @Test("a valid show intent starts a dashboard with a generation token")
    func showStartsDashboard() {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        #expect(router.isShowing)
        #expect(router.activeType == .nowPlaying)
        #expect(router.trackedDashboardId == "airplay_ap1234567890ab")
        #expect(router.generation != nil)
        guard case .show(let playerId, let type, _) = spy.effects.first else {
            Issue.record("expected show effect")
            return
        }
        #expect(playerId == "ap1234567890ab")
        #expect(type == .nowPlaying)
    }

    @Test("identical intent redelivery is idempotent (session and generation kept)")
    func idempotentRedelivery() {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        let generation = router.generation
        // Same server/type/player, fresh viewer code, changed dashboard id.
        let redelivered = intent(replacing: [
            ("dashboard%3DABC123", "dashboard%3DZZZ999"),
            ("dashboard_id=airplay_ap1234567890ab", "dashboard_id=airplay_new"),
        ])
        router.handleParseResult(.show(redelivered))
        #expect(spy.effects.count == 1)
        #expect(router.generation == generation)
        // The changed endpoint id is adopted for session tracking.
        #expect(router.trackedDashboardId == "airplay_new")
    }

    @Test("an intent for a different player replaces the dashboard")
    func differentPlayerReplaces() {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        let firstGeneration = router.generation
        let other = intent(replacing: [("player%253Dap1234567890ab", "player%253Dap00ff00ff00ff")])
        router.handleParseResult(.show(other))
        #expect(spy.effects.count == 2)
        #expect(router.generation != firstGeneration)
        guard case .show(let playerId, _, _) = spy.effects.last else {
            Issue.record("expected show effect")
            return
        }
        #expect(playerId == "ap00ff00ff00ff")
    }

    @Test("invalid URIs cause no state change")
    func invalidNoStateChange() {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        let generation = router.generation
        router.handleParseResult(.invalid(reason: "wrong scheme"))
        #expect(router.isShowing)
        #expect(router.generation == generation)
        #expect(spy.effects.count == 1)
    }

    @Test("session list without our dashboard id hides the dashboard")
    func absentSessionHides() throws {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        let generation = try #require(router.generation)
        router.handleSessions(
            [DashboardSession(dashboardId: "other", type: "party", playerId: nil)],
            generation: generation
        )
        #expect(!router.isShowing)
        #expect(spy.effects.last == .hide)
    }

    @Test("session list with a matching session keeps showing")
    func matchingSessionKeeps() throws {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        let generation = try #require(router.generation)
        router.handleSessions(
            [
                DashboardSession(
                    dashboardId: "airplay_ap1234567890ab",
                    type: "now_playing",
                    playerId: "ap1234567890ab"
                )
            ],
            generation: generation
        )
        #expect(router.isShowing)
        #expect(spy.effects.count == 1)
        #expect(router.sessionTrackingAvailable == true)
    }

    @Test("a session with a different player is adopted as a replacement")
    func differentSessionAdopts() throws {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        let firstGeneration = try #require(router.generation)
        router.handleSessions(
            [
                DashboardSession(
                    dashboardId: "airplay_ap1234567890ab",
                    type: "now_playing",
                    playerId: "ap00ff00ff00ff"
                )
            ],
            generation: firstGeneration
        )
        #expect(router.generation != firstGeneration)
        guard case .adopt(let type, let playerId, _) = spy.effects.last else {
            Issue.record("expected adopt effect")
            return
        }
        #expect(type == .nowPlaying)
        #expect(playerId == "ap00ff00ff00ff")
        // The launch URI for the same replacement then lands idempotently.
        let uriCount = spy.effects.count
        let other = intent(replacing: [("player%253Dap1234567890ab", "player%253Dap00ff00ff00ff")])
        router.handleParseResult(.show(other))
        #expect(spy.effects.count == uriCount)
    }

    @Test("a server session list switching the dashboard type is adopted in place")
    func wireSessionTypeSwitchAdopts() throws {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        let generation = try #require(router.generation)
        let json = """
            [{"dashboard_id":"airplay_ap1234567890ab","name":"Apple TV",\
            "dashboard":"party","player_id":null}]
            """
        let sessions = try JSONDecoder().decode([DashboardSession].self, from: Data(json.utf8))
        router.handleSessions(sessions, generation: generation)
        guard case .adopt(let type, let playerId, _) = spy.effects.last else {
            Issue.record("expected adopt effect")
            return
        }
        #expect(type == .party)
        #expect(playerId == nil)
        #expect(router.activeType == .party)
    }

    @Test("a session switching to an unknown type shows unsupported")
    func unknownSessionType() throws {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        let generation = try #require(router.generation)
        router.handleSessions(
            [DashboardSession(dashboardId: "airplay_ap1234567890ab", type: "karaoke")],
            generation: generation
        )
        guard case .unsupported(let reason) = spy.effects.last else {
            Issue.record("expected unsupported effect")
            return
        }
        #expect(reason.contains("karaoke"))
    }

    @Test("stale session updates from a replaced generation are discarded")
    func staleGenerationRejected() throws {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        let staleGeneration = try #require(router.generation)
        let other = intent(replacing: [("player%253Dap1234567890ab", "player%253Dap00ff00ff00ff")])
        router.handleParseResult(.show(other))
        // An empty session list from the old session would have hidden us.
        router.handleSessions([], generation: staleGeneration)
        #expect(router.isShowing)
        #expect(!spy.effects.contains(.hide))
    }

    @Test("URI-only fallback keeps showing when session commands are missing")
    func uriOnlyFallback() {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        router.handleSessionTrackingUnavailable()
        #expect(router.sessionTrackingAvailable == false)
        #expect(router.isShowing)
        #expect(!spy.effects.contains(.hide))
    }

    @Test("hide clears all session state")
    func hideClears() {
        let (router, spy) = makeRouter()
        router.handleParseResult(.show(goldenIntent))
        router.hide()
        #expect(!router.isShowing)
        #expect(router.generation == nil)
        #expect(router.trackedDashboardId == nil)
        #expect(spy.effects.last == .hide)
        // A second hide is a no-op.
        router.hide()
        #expect(spy.effects.filter { $0 == .hide }.count == 1)
    }

    @Test("unsupported parse results surface the unsupported state")
    func unsupportedParse() {
        let (router, spy) = makeRouter()
        router.handleParseResult(.unsupported(reason: "contract version 2"))
        #expect(spy.effects.last == .unsupported("contract version 2"))
    }
}
