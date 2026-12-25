import Foundation

/// Dashboard types shared with the server (`DashboardType` values).
public enum DashboardType: String, Sendable, Codable, CaseIterable {
    case nowPlaying = "now_playing"
    case party = "party"
    case musicQuiz = "music_quiz"
}

/// A fully validated `musicassistant://dashboard/show` launch intent (contract v1).
public struct LaunchIntent: Sendable, Equatable {
    /// Contract versions this app can handle.
    public static let supportedVersions: Set<Int> = [1]

    public let version: Int
    public let type: DashboardType
    /// The server origin (scheme://host:port) derived from the target URL.
    public let serverOrigin: URL
    /// One-time viewer join code from the target's `dashboard` query value, if present.
    public let viewerCode: String?
    /// The dashboard route from the target's `path` query value (e.g. "/now-playing?player=x").
    public let route: String
    /// Player id derived from the route (`player` query value); always set for `now_playing`.
    public let playerId: String?
    /// The adapter's registered dashboard endpoint id for this Apple TV.
    public let dashboardId: String

    /// Key for idempotency comparison: same server origin + type + player keeps the session.
    public struct IdempotencyKey: Sendable, Equatable, Hashable {
        public let serverOrigin: String
        public let type: DashboardType
        public let playerId: String?
    }

    public var idempotencyKey: IdempotencyKey {
        IdempotencyKey(
            serverOrigin: serverOrigin.absoluteString,
            type: type,
            playerId: playerId
        )
    }

    /// Loggable description with the viewer code and full target masked.
    public var redactedDescription: String {
        "LaunchIntent(v=\(version) type=\(type.rawValue) dashboard_id=\(dashboardId) "
            + "target_origin=\(serverOrigin.absoluteString) player=\(playerId ?? "-") "
            + "dashboard=<redacted>)"
    }
}

/// Outcome of parsing a candidate launch URI.
public enum LaunchIntentParseResult: Sendable, Equatable {
    /// A valid v1 show intent.
    case show(LaunchIntent)
    /// Recognized but not usable; the app must present the unsupported state.
    case unsupported(reason: String)
    /// Not a valid launch URI; must be rejected without state changes.
    case invalid(reason: String)
}

/// Pure parser + validator for the v1 launch URI per docs/launch-contract.md.
public enum LaunchIntentParser {
    /// Hosts that indicate the remote-access URL form, unsupported in v1.
    static let remoteAccessHosts: Set<String> = ["app.music-assistant.io"]

    public static func parse(_ url: URL) -> LaunchIntentParseResult {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return .invalid(reason: "unparseable URI")
        }
        guard components.scheme?.lowercased() == "musicassistant" else {
            return .invalid(reason: "wrong scheme")
        }
        guard components.host?.lowercased() == "dashboard" else {
            return .invalid(reason: "wrong host")
        }
        guard components.path == "/show" else {
            return .invalid(reason: "unknown action")
        }

        // Unknown extra query parameters are ignored (forward compatibility);
        // for duplicated parameters the first occurrence wins.
        var params: [String: String] = [:]
        for item in components.queryItems ?? [] where params[item.name] == nil {
            params[item.name] = item.value
        }

        guard let versionRaw = params["v"] else {
            return .invalid(reason: "missing contract version (v)")
        }
        guard let version = Int(versionRaw) else {
            return .invalid(reason: "malformed contract version (v)")
        }
        guard LaunchIntent.supportedVersions.contains(version) else {
            let supported = LaunchIntent.supportedVersions.sorted()
                .map(String.init).joined(separator: ",")
            return .unsupported(
                reason: String(
                    localized: "contract version \(version) is not supported (app supports \(supported))",
                    comment: "The contract is the technical agreement on how the server opens this app. %1$lld is the version the server uses, %2$@ stands for the versions the app knows."
                )
            )
        }

        guard let typeRaw = params["type"], !typeRaw.isEmpty else {
            return .invalid(reason: "missing dashboard type")
        }
        guard let type = DashboardType(rawValue: typeRaw) else {
            return .unsupported(
                reason: String(
                    localized: "unknown dashboard type '\(typeRaw)'",
                    comment: "A dashboard is a full-screen display on the TV. %@ is the technical name of one that the app does not know."
                )
            )
        }

        guard let dashboardId = params["dashboard_id"], !dashboardId.isEmpty else {
            return .invalid(reason: "missing dashboard_id")
        }

        guard let targetRaw = params["target"], !targetRaw.isEmpty else {
            return .invalid(reason: "missing target")
        }
        // The query item value arrives URL-decoded once; it must now parse as an
        // absolute http(s) URL.
        guard let target = URLComponents(string: targetRaw),
            let targetScheme = target.scheme?.lowercased(),
            let targetHost = target.host, !targetHost.isEmpty
        else {
            return .invalid(reason: "malformed target URL")
        }
        guard targetScheme == "http" || targetScheme == "https" else {
            return .invalid(reason: "target is not an http(s) URL")
        }
        if Self.remoteAccessHosts.contains(targetHost.lowercased()) {
            return .unsupported(
                reason: String(
                    localized: """
                        remote-access dashboard URLs are not supported; \
                        the server must be reachable on the local network
                        """,
                    comment: "A dashboard is a full-screen display on the TV. Remote access is reaching the server over the internet."
                )
            )
        }

        guard let origin = Self.origin(scheme: targetScheme, host: targetHost, port: target.port)
        else {
            return .invalid(reason: "malformed target URL")
        }

        var viewerCode: String?
        var route = "/"
        for item in target.queryItems ?? [] {
            switch item.name {
            case "dashboard" where viewerCode == nil:
                viewerCode = item.value
            case "path" where route == "/":
                route = item.value ?? "/"
            default:
                break
            }
        }

        let playerId = Self.playerId(fromRoute: route)
        if type == .nowPlaying, playerId == nil {
            return .invalid(reason: "now_playing target has no derivable player")
        }

        let intent = LaunchIntent(
            version: version,
            type: type,
            serverOrigin: origin,
            viewerCode: viewerCode,
            route: route,
            playerId: playerId,
            dashboardId: dashboardId
        )
        return .show(intent)
    }

    /// Normalized origin URL (lowercased scheme/host, explicit port) for stable comparison.
    static func origin(scheme: String, host: String, port: Int?) -> URL? {
        let defaultPort = scheme == "https" ? 443 : 80
        let resolvedPort = port ?? defaultPort
        var components = URLComponents()
        components.scheme = scheme
        components.host = host.lowercased()
        components.port = resolvedPort
        return components.url
    }

    /// Derive the player id from a dashboard route such as "/now-playing?player=ap123".
    static func playerId(fromRoute route: String) -> String? {
        guard let routeComponents = URLComponents(string: route) else { return nil }
        for item in routeComponents.queryItems ?? [] where item.name == "player" {
            if let value = item.value, !value.isEmpty { return value }
        }
        return nil
    }
}

/// Masks sensitive values (viewer codes, full targets, tokens) in arbitrary log text.
/// See docs/launch-contract.md, "Logging and redaction".
public enum LaunchIntentRedaction {
    /// Replace `target=...`, `dashboard=...`, `viewer_key=...` and token query values
    /// with a redaction marker. Safe to apply to any string that is about to be logged.
    public static func redact(_ text: String) -> String {
        var result = maskParameter(named: "target", in: text)
        result = maskParameter(named: "dashboard", in: result)
        result = maskParameter(named: "viewer_key", in: result)
        result = maskParameter(named: "token", in: result)
        result = maskParameter(named: "access_token", in: result)
        return result
    }

    private static func maskParameter(named name: String, in text: String) -> String {
        // Matches `name=value` where value runs until a literal parameter separator,
        // whitespace or quote. Percent-encoded separators inside the value (e.g. the
        // %26 of an encoded target URL) are part of the value and masked with it.
        // The assignment itself may be percent-encoded too (`name%3Dvalue`), as in
        // the encoded `path` of a decoded target.
        let pattern = "(?i)(\(name)(?:=|%3D))[^&\\s\"']+"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(
            in: text, range: range, withTemplate: "$1<redacted>"
        )
    }
}
