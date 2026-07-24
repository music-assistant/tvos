import Foundation
import MusicAssistantKit

/// State source for the Party dashboard display.
///
/// Holds the guest-safe party configuration and the guest join URL (rendered as
/// a QR code), plus a `NowPlayingModel` bound to the party queue so current
/// playback is rendered with exactly the same snapshot/event/anchor machinery as
/// the Now Playing dashboard.
@MainActor
@Observable
public final class PartyDashboardModel {
    public private(set) var config: PartyConfig?
    public private(set) var joinURL: String?
    /// Playback of the party queue; nil until the party player is resolved.
    public private(set) var playback: NowPlayingModel?
    public private(set) var hasConfig = false

    public init() {}

    /// QR payload: the guest join URL. Nil hides the QR (guest access disabled).
    public var qrContent: String? { joinURL }

    /// Dashboard title: the configured party name, or a default.
    public var title: String {
        if let name = config?.partyName, !name.isEmpty { return name }
        return "Party"
    }

    /// Hint shown under the QR code.
    public var joinHint: String {
        if let text = config?.qrText, !text.isEmpty { return text }
        return "Scan to join the party"
    }

    /// Whether to show the per-track progress bar (party configuration).
    public var showsProgressBar: Bool { config?.showProgressBar ?? true }

    /// Apply the party configuration and join URL fetched on show/reconnect.
    public func applyConfig(_ config: PartyConfig, joinURL: String?) {
        self.config = config
        self.joinURL = joinURL
        self.hasConfig = true
    }

    /// Bind playback to the resolved party queue, returning the model to
    /// snapshot. A fresh model detaches any previous one, so its identity gates
    /// stale snapshots and events still in flight for the old queue.
    @discardableResult
    public func bindPlayback(playerId: String) -> NowPlayingModel {
        let model = NowPlayingModel(playerId: playerId)
        playback = model
        return model
    }

    /// Route a player/queue event into the playback model.
    public func apply(event: EventMessage, now: Date = Date()) {
        playback?.apply(event: event, now: now)
    }
}
