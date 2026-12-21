import Foundation

import MusicAssistantKit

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
        + "%2526dashboard_id%253Dairplay_ap1234567890ab%2526viewer_key%253DK3y-x_Y"

    /// A Party dashboard launch URI (route `/party`, no player).
    static let partyLaunchURI =
        "musicassistant://dashboard/show?v=1&type=party"
        + "&dashboard_id=airplay_ap1234567890ab"
        + "&target=http%3A%2F%2F192.168.1.10%3A8095%2F%3Fdashboard%3DABC123"
        + "%26path%3D%252Fparty"
        + "%253Fdashboard_id%253Dairplay_ap1234567890ab%2526viewer_key%253DK3y-x_Y"

    /// A Music Quiz dashboard launch URI (route `/music-quiz/dashboard`, no player).
    static let musicQuizLaunchURI =
        "musicassistant://dashboard/show?v=1&type=music_quiz"
        + "&dashboard_id=airplay_ap1234567890ab"
        + "&target=http%3A%2F%2F192.168.1.10%3A8095%2F%3Fdashboard%3DABC123"
        + "%26path%3D%252Fmusic-quiz%252Fdashboard"
        + "%253Fdashboard_id%253Dairplay_ap1234567890ab%2526viewer_key%253DK3y-x_Y"
}

/// A probe HTTP getter that always fails, so routing tests never touch the LAN:
/// the identity probe throws and the connect path is never reached.
struct FailingHTTPGetter: HTTPGetting {
    func get(_ url: URL) async throws -> Data {
        throw MAServerProbeError.invalidResponse
    }
}
