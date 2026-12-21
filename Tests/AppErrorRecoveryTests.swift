import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
@Suite("Recovery from the error state")
struct AppErrorRecoveryTests {
    private func makeAppState() -> AppState {
        AppState(
            tokenStore: InMemoryTokenStore(),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!,
            identityProbe: ServerIdentityProbe(http: FailingHTTPGetter())
        )
    }

    private var goldenURL: URL {
        URL(string: Fixtures.goldenLaunchURI)!
    }

    /// Wait until the app reaches the error phase (the failing probe runs async).
    private func waitForError(_ appState: AppState) async {
        for _ in 0..<200 {
            if case .error = appState.phase { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("never reached the error phase: \(appState.phase)")
    }

    @Test("a repeated cast after an unreachable server starts a fresh session")
    func castAfterProbeFailure() async {
        let appState = makeAppState()
        appState.handleOpenURL(goldenURL)
        await waitForError(appState)

        appState.handleOpenURL(goldenURL)
        #expect(appState.phase == .connecting)
        #expect(appState.router.isShowing)
    }

    @Test("a repeated cast after an authentication failure starts a fresh session")
    func castAfterAuthFailure() {
        let appState = makeAppState()
        appState.handleOpenURL(goldenURL)
        appState.handleSessionStatus(.stopped(.authFailed("viewer session expired")))
        #expect(appState.phase == .error(message: "viewer session expired"))
        #expect(!appState.router.isShowing)

        appState.handleOpenURL(goldenURL)
        #expect(appState.phase == .connecting)
    }
}
