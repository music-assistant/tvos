import Testing

@testable import MusicAssistant

@MainActor
@Suite("Home header")
struct HomeViewTests {
    @Test("under the title the server's name shows what it adds to the app's name",
        arguments: [
            ("Music Assistant", nil),
            ("Music Assistant (homeassistant)", "homeassistant"),
            ("Living Room Server", "Living Room Server"),
            ("Music Assistant Downstairs", "Music Assistant Downstairs"),
        ] as [(String, String?)])
    func serverSubtitle(name: String, subtitle: String?) {
        #expect(HomeView.serverSubtitle(for: name) == subtitle)
    }
}
