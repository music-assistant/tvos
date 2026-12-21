import Foundation
import Testing

@testable import MusicAssistant

@Suite("Launch URI parsing (contract v1)")
struct LaunchIntentTests {
    private func parse(_ uri: String) -> LaunchIntentParseResult {
        guard let url = URL(string: uri) else {
            Issue.record("test URI does not parse as URL: \(uri)")
            return .invalid(reason: "test")
        }
        return LaunchIntentParser.parse(url)
    }

    @Test("golden vector from the contract document")
    func goldenVector() throws {
        let result = parse(Fixtures.goldenLaunchURI)
        guard case .show(let intent) = result else {
            Issue.record("expected .show, got \(result)")
            return
        }
        #expect(intent.version == 1)
        #expect(intent.type == .nowPlaying)
        #expect(intent.dashboardId == "airplay_ap1234567890ab")
        #expect(intent.serverOrigin.absoluteString == "http://192.168.1.10:8095")
        #expect(intent.viewerCode == "ABC123")
        #expect(
            intent.route
                == "/now-playing?player=ap1234567890ab"
                + "&dashboard_id=airplay_ap1234567890ab&viewer_key=K3y-x_Y"
        )
        #expect(intent.playerId == "ap1234567890ab")
    }

    @Test("unknown extra query parameters are ignored")
    func extraParamsIgnored() {
        let result = parse(Fixtures.goldenLaunchURI + "&future_param=zzz&x=1")
        guard case .show(let intent) = result else {
            Issue.record("expected .show, got \(result)")
            return
        }
        #expect(intent.playerId == "ap1234567890ab")
    }

    @Test("wrong scheme is invalid")
    func wrongScheme() {
        let uri = Fixtures.goldenLaunchURI.replacingOccurrences(
            of: "musicassistant://", with: "https://"
        )
        #expect(parse(uri) == .invalid(reason: "wrong scheme"))
    }

    @Test("wrong host is invalid")
    func wrongHost() {
        let uri = Fixtures.goldenLaunchURI.replacingOccurrences(
            of: "://dashboard/", with: "://settings/"
        )
        #expect(parse(uri) == .invalid(reason: "wrong host"))
    }

    @Test("unknown action is invalid")
    func wrongAction() {
        let uri = Fixtures.goldenLaunchURI.replacingOccurrences(of: "/show?", with: "/hide?")
        #expect(parse(uri) == .invalid(reason: "unknown action"))
    }

    @Test("missing v is invalid")
    func missingVersion() {
        let uri = Fixtures.goldenLaunchURI.replacingOccurrences(of: "v=1&", with: "")
        guard case .invalid = parse(uri) else {
            Issue.record("expected .invalid")
            return
        }
    }

    @Test("v=2 is unsupported (message names both versions)")
    func unsupportedVersion() {
        let uri = Fixtures.goldenLaunchURI.replacingOccurrences(of: "v=1", with: "v=2")
        guard case .unsupported(let reason) = parse(uri) else {
            Issue.record("expected .unsupported")
            return
        }
        #expect(reason.contains("2"))
        #expect(reason.contains("1"))
    }

    @Test("unknown dashboard type is unsupported")
    func unknownType() {
        let uri = Fixtures.goldenLaunchURI.replacingOccurrences(
            of: "type=now_playing", with: "type=karaoke"
        )
        guard case .unsupported(let reason) = parse(uri) else {
            Issue.record("expected .unsupported")
            return
        }
        #expect(reason.contains("karaoke"))
    }

    @Test("malformed target is invalid")
    func malformedTarget() {
        let uri =
            "musicassistant://dashboard/show?v=1&type=party&dashboard_id=d1&target=not%20a%20url"
        guard case .invalid = parse(uri) else {
            Issue.record("expected .invalid")
            return
        }
    }

    @Test("non-http target is invalid")
    func nonHTTPTarget() {
        let uri =
            "musicassistant://dashboard/show?v=1&type=party&dashboard_id=d1"
            + "&target=ftp%3A%2F%2Fhost%2Fx"
        #expect(parse(uri) == .invalid(reason: "target is not an http(s) URL"))
    }

    @Test("now_playing without derivable player is invalid")
    func nowPlayingWithoutPlayer() {
        let uri =
            "musicassistant://dashboard/show?v=1&type=now_playing&dashboard_id=d1"
            + "&target=http%3A%2F%2F192.168.1.10%3A8095%2F%3Fdashboard%3DABC%26path%3D%252Fnow-playing"
        #expect(parse(uri) == .invalid(reason: "now_playing target has no derivable player"))
    }

    @Test("remote-access target host is unsupported")
    func remoteAccessTarget() {
        let uri =
            "musicassistant://dashboard/show?v=1&type=now_playing&dashboard_id=d1"
            + "&target=https%3A%2F%2Fapp.music-assistant.io%2F%3Fremote_id%3Dabc"
            + "%26dashboard%3DABC%26path%3D%252Fnow-playing%253Fplayer%253Dap1"
        guard case .unsupported(let reason) = parse(uri) else {
            Issue.record("expected .unsupported")
            return
        }
        #expect(reason.contains("local"))
    }

    @Test("party route without player is valid")
    func partyWithoutPlayer() {
        let uri =
            "musicassistant://dashboard/show?v=1&type=party&dashboard_id=d1"
            + "&target=http%3A%2F%2F192.168.1.10%3A8095%2F%3Fdashboard%3DABC%26path%3D%252Fparty"
        guard case .show(let intent) = parse(uri) else {
            Issue.record("expected .show")
            return
        }
        #expect(intent.type == .party)
        #expect(intent.playerId == nil)
        #expect(intent.route == "/party")
    }

    @Test("missing dashboard_id is invalid")
    func missingDashboardId() {
        let uri = Fixtures.goldenLaunchURI.replacingOccurrences(
            of: "&dashboard_id=airplay_ap1234567890ab", with: ""
        )
        #expect(parse(uri) == .invalid(reason: "missing dashboard_id"))
    }
}

@Suite("Launch intent idempotency key")
struct IdempotencyKeyTests {
    private func intent(_ uri: String) -> LaunchIntent? {
        guard let url = URL(string: uri), case .show(let intent) = LaunchIntentParser.parse(url)
        else { return nil }
        return intent
    }

    @Test("same server+type+player compares equal despite a fresh viewer code")
    func equalAcrossViewerCodes() throws {
        let first = try #require(intent(Fixtures.goldenLaunchURI))
        let redelivered = Fixtures.goldenLaunchURI.replacingOccurrences(
            of: "dashboard%3DABC123", with: "dashboard%3DZZZ999"
        )
        let second = try #require(intent(redelivered))
        #expect(first.idempotencyKey == second.idempotencyKey)
    }

    @Test("different player produces a different key")
    func differentPlayer() throws {
        let first = try #require(intent(Fixtures.goldenLaunchURI))
        let other = Fixtures.goldenLaunchURI.replacingOccurrences(
            of: "player%253Dap1234567890ab", with: "player%253Dap0000000000ff"
        )
        let second = try #require(intent(other))
        #expect(first.idempotencyKey != second.idempotencyKey)
    }

    @Test("different server origin produces a different key")
    func differentServer() throws {
        let first = try #require(intent(Fixtures.goldenLaunchURI))
        let other = Fixtures.goldenLaunchURI.replacingOccurrences(
            of: "192.168.1.10%3A8095", with: "192.168.1.99%3A8095"
        )
        let second = try #require(intent(other))
        #expect(first.idempotencyKey != second.idempotencyKey)
    }

    @Test("origin is normalized with an explicit default port")
    func originNormalization() {
        let url = LaunchIntentParser.origin(scheme: "http", host: "MyServer.local", port: nil)
        #expect(url?.absoluteString == "http://myserver.local:80")
    }
}

@Suite("Redaction")
struct RedactionTests {
    @Test("viewer code and full target are masked in launch URIs")
    func masksLaunchURI() {
        let redacted = LaunchIntentRedaction.redact(Fixtures.goldenLaunchURI)
        #expect(!redacted.contains("ABC123"))
        #expect(!redacted.contains("192.168.1.10%3A8095"))
        #expect(redacted.contains("target=<redacted>"))
        #expect(redacted.contains("type=now_playing"))
        #expect(redacted.contains("dashboard_id=airplay_ap1234567890ab"))
    }

    @Test("dashboard code is masked in decoded target URLs")
    func masksDecodedTarget() {
        let text = "loading http://192.168.1.10:8095/?dashboard=SECRET42&path=%2Fparty now"
        let redacted = LaunchIntentRedaction.redact(text)
        #expect(!redacted.contains("SECRET42"))
        #expect(redacted.contains("dashboard=<redacted>"))
        #expect(redacted.contains("path=%2Fparty"))
    }

    @Test("the viewer key is masked in dashboard routes")
    func masksViewerKey() {
        let route = "/party?dashboard_id=airplay_ap1234567890ab&viewer_key=K3y-x_Y"
        let redacted = LaunchIntentRedaction.redact("showing \(route)")
        #expect(!redacted.contains("K3y-x_Y"))
        #expect(redacted.contains("viewer_key=<redacted>"))
        #expect(redacted.contains("dashboard_id=airplay_ap1234567890ab"))
    }

    @Test("the viewer key is masked in the encoded path of a decoded target")
    func masksEncodedViewerKey() {
        let target =
            "http://192.168.1.10:8095/?dashboard=SECRET42"
            + "&path=%2Fparty%3Fdashboard_id%3Dairplay_ap1234567890ab%26viewer_key%3DK3y-x_Y"
        let redacted = LaunchIntentRedaction.redact("loading \(target) now")
        #expect(!redacted.contains("K3y-x_Y"))
        #expect(redacted.contains("viewer_key%3D<redacted>"))
        #expect(redacted.contains("dashboard_id%3Dairplay_ap1234567890ab"))
    }

    @Test("tokens are masked")
    func masksTokens() {
        let redacted = LaunchIntentRedaction.redact("auth with token=eyJhbGciOi.abc.def done")
        #expect(!redacted.contains("eyJhbGciOi"))
        #expect(redacted.contains("token=<redacted>"))
    }

    @Test("redactedDescription exposes origin and type but not the code")
    func redactedDescription() throws {
        let url = try #require(URL(string: Fixtures.goldenLaunchURI))
        guard case .show(let intent) = LaunchIntentParser.parse(url) else {
            Issue.record("expected .show")
            return
        }
        let description = intent.redactedDescription
        #expect(description.contains("http://192.168.1.10:8095"))
        #expect(description.contains("now_playing"))
        #expect(!description.contains("ABC123"))
    }
}
