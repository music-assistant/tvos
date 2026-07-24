import Foundation

/// Public configuration of the Party dashboard, as returned by the guest-safe
/// `party/config` command (server `PartyConfig` dataclass). Decoded tolerantly:
/// every field falls back to a safe default so a partial or forward-extended
/// payload still yields a usable value.
public struct PartyConfig: Codable, Sendable, Equatable {
    /// Optional custom party name shown as the dashboard title.
    public let partyName: String?
    /// Optional custom hint text shown under the join QR code.
    public let qrText: String?
    /// Shared playback mode: `venue` (a real player plays out loud) or `remote`
    /// (silent-disco; every guest device is its own receiver).
    public let mode: String
    /// Whether the display should show a per-track progress bar.
    public let showProgressBar: Bool
    /// Whether karaoke mode (synced lyrics) is enabled for the party.
    public let karaokeMode: Bool
    /// Whether the display should shift periodically to avoid burn-in.
    public let antiBurnIn: Bool
    /// Badge colour (hex) for guest-requested tracks.
    public let requestBadgeColor: String?
    /// Badge colour (hex) for boosted tracks.
    public let boostBadgeColor: String?

    enum CodingKeys: String, CodingKey {
        case partyName = "party_name"
        case qrText = "qr_text"
        case mode
        case showProgressBar = "show_progress_bar"
        case karaokeMode = "karaoke_mode"
        case antiBurnIn = "anti_burn_in"
        case requestBadgeColor = "request_badge_color"
        case boostBadgeColor = "boost_badge_color"
    }

    public init(
        partyName: String? = nil,
        qrText: String? = nil,
        mode: String = "venue",
        showProgressBar: Bool = false,
        karaokeMode: Bool = false,
        antiBurnIn: Bool = true,
        requestBadgeColor: String? = nil,
        boostBadgeColor: String? = nil
    ) {
        self.partyName = partyName
        self.qrText = qrText
        self.mode = mode
        self.showProgressBar = showProgressBar
        self.karaokeMode = karaokeMode
        self.antiBurnIn = antiBurnIn
        self.requestBadgeColor = requestBadgeColor
        self.boostBadgeColor = boostBadgeColor
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Empty strings from the server mean "unset"; normalize them to nil so
        // the display falls back to its own defaults.
        partyName = Self.nonEmpty(
            try container.decodeIfPresent(String.self, forKey: .partyName)
        )
        qrText = Self.nonEmpty(try container.decodeIfPresent(String.self, forKey: .qrText))
        mode = try container.decodeIfPresent(String.self, forKey: .mode) ?? "venue"
        showProgressBar =
            try container.decodeIfPresent(Bool.self, forKey: .showProgressBar) ?? false
        karaokeMode = try container.decodeIfPresent(Bool.self, forKey: .karaokeMode) ?? false
        antiBurnIn = try container.decodeIfPresent(Bool.self, forKey: .antiBurnIn) ?? true
        requestBadgeColor = Self.nonEmpty(
            try container.decodeIfPresent(String.self, forKey: .requestBadgeColor)
        )
        boostBadgeColor = Self.nonEmpty(
            try container.decodeIfPresent(String.self, forKey: .boostBadgeColor)
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }
}

/// Guest-safe read commands for the Party dashboard.
///
/// A thin, stateless wrapper over any `MACommandSending` connection. The three
/// getters are the public state the big-screen display needs: the join URL for
/// the QR code, the party configuration, and the queue whose playback to mirror.
public struct PartyDashboardClient: Sendable {
    private let connection: any MACommandSending

    /// Create a client bound to one authenticated connection.
    ///
    /// :param connection: The authenticated connection commands are sent over.
    public init(connection: any MACommandSending) {
        self.connection = connection
    }

    /// Fetch the party configuration (`party/config`).
    public func config() async throws -> PartyConfig {
        try await connection.request("party/config", as: PartyConfig.self)
    }

    /// Fetch the guest join URL to render as a QR code (`party/url`).
    ///
    /// :returns: The join URL, or nil when guest access is disabled.
    public func joinURL() async throws -> String? {
        try await connection.rawRequest("party/url", args: nil).stringValue
    }

    /// Fetch the id of the queue party playback runs on (`party/player`).
    ///
    /// :returns: The party queue id, or nil when no player is available.
    public func partyPlayerId() async throws -> String? {
        try await connection.rawRequest("party/player", args: nil).stringValue
    }
}
