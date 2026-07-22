import Foundation

@testable import MusicAssistant

/// App-side fixtures: the launch contract's golden vector. Wire-format JSON
/// fixtures live in MusicAssistantKit's WireFixtures.
enum Fixtures {
    /// The launch contract's example URI (docs/launch-contract.md) — golden test vector.
    static let goldenLaunchURI =
        "musicassistant://dashboard/show?v=1&type=now_playing"
        + "&dashboard_id=airplay_ap1234567890ab"
        + "&target=http%3A%2F%2F192.168.1.10%3A8095%2F%3Fdashboard%3DABC123"
        + "%26path%3D%252Fnow-playing%253Fplayer%253Dap1234567890ab"
}
