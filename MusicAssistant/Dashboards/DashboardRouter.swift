import Foundation
import MusicAssistantKit

/// Effects requested by the router; executed by the app layer.
@MainActor
public protocol DashboardRouterDelegate: AnyObject {
    /// Start showing a dashboard for a fresh or replacing launch intent.
    func routerShowDashboard(_ intent: LaunchIntent, generation: UUID)
    /// Switch the displayed dashboard in place (server-side replacement observed
    /// via the session list; the connection and credentials stay as they are).
    func routerAdoptSession(type: DashboardType, playerId: String?, generation: UUID)
    /// Return to the home screen: cancel subscriptions, tear down a guest-only session.
    func routerHideDashboard()
    /// Present the unsupported-dashboard state.
    func routerEnterUnsupported(reason: String)
}

/// Session-lifecycle rules from docs/launch-contract.md:
/// launch-intent idempotency and replacement, `dashboard/sessions` matching by
/// dashboard_id, hide-on-absent-session, stale-event rejection via a generation
/// token, and a URI-only fallback when the server has no dashboard commands.
@MainActor
public final class DashboardRouter {
    public private(set) var activeKey: LaunchIntent.IdempotencyKey?
    public private(set) var activeType: DashboardType?
    public private(set) var activePlayerId: String?
    /// The dashboard endpoint id used to find our own session in session lists.
    public private(set) var trackedDashboardId: String?
    /// Token identifying the current dashboard session; events carrying another
    /// generation are stale and must be discarded.
    public private(set) var generation: UUID?
    /// nil = unknown, false = server has no dashboard session commands
    /// (URI-only lifecycle), true = session tracking active.
    public private(set) var sessionTrackingAvailable: Bool?

    public weak var delegate: (any DashboardRouterDelegate)?

    public init(delegate: (any DashboardRouterDelegate)? = nil) {
        self.delegate = delegate
    }

    public var isShowing: Bool { activeKey != nil }

    /// Handle the outcome of parsing a delivered launch URI.
    public func handleParseResult(_ result: LaunchIntentParseResult) {
        switch result {
        case .invalid(let reason):
            // rejected without state changes
            Log.dashboard.warning("Rejected invalid launch URI: \(reason)")
        case .unsupported(let reason):
            Log.dashboard.info("Unsupported launch URI: \(reason)")
            delegate?.routerEnterUnsupported(reason: reason)
        case .show(let intent):
            handleShow(intent)
        }
    }

    /// Apply a session list (from `dashboard/sessions` or the
    /// DASHBOARD_SESSIONS_UPDATED event) observed under `generation`.
    public func handleSessions(_ sessions: [DashboardSession], generation eventGeneration: UUID) {
        guard eventGeneration == generation else {
            Log.dashboard.debug("Discarding stale session update")
            return
        }
        guard let trackedDashboardId, isShowing else { return }
        sessionTrackingAvailable = true

        guard let own = sessions.first(where: { $0.dashboardId == trackedDashboardId }) else {
            Log.dashboard.info("Own dashboard session gone; hiding")
            hide()
            return
        }
        // Without a type we cannot compare; keep showing.
        guard let sessionTypeRaw = own.type else { return }
        guard let sessionType = DashboardType(rawValue: sessionTypeRaw) else {
            Log.dashboard.info("Session switched to unknown type '\(sessionTypeRaw)'")
            let newGeneration = UUID()
            generation = newGeneration
            activeKey = nil
            activeType = nil
            activePlayerId = nil
            delegate?.routerEnterUnsupported(
                reason: String(
                    localized: "dashboard type '\(sessionTypeRaw)' is not supported by this app",
                    comment: "A dashboard is a full-screen display on the TV. %@ is the technical name of one that the app does not know."
                )
            )
            return
        }
        if sessionType == activeType, own.playerId == activePlayerId {
            return
        }
        // Replacement observed through the session list; adopt it in place.
        // A launch URI for the same replacement may still arrive and will then
        // hit the idempotency check.
        Log.dashboard.info(
            "Session replaced: type=\(sessionType.rawValue) player=\(own.playerId ?? "-")"
        )
        let newGeneration = UUID()
        generation = newGeneration
        activeType = sessionType
        activePlayerId = own.playerId
        if let key = activeKey {
            activeKey = LaunchIntent.IdempotencyKey(
                serverOrigin: key.serverOrigin, type: sessionType, playerId: own.playerId
            )
        }
        delegate?.routerAdoptSession(
            type: sessionType, playerId: own.playerId, generation: newGeneration
        )
    }

    /// The server answered `dashboard/sessions` with "invalid command":
    /// fall back to URI-only lifecycle (stay showing until replaced).
    public func handleSessionTrackingUnavailable() {
        sessionTrackingAvailable = false
        Log.dashboard.info("Server has no dashboard session commands; URI-only lifecycle")
    }

    /// Hide: return to the home screen and drop all session state.
    public func hide() {
        guard isShowing else { return }
        activeKey = nil
        activeType = nil
        activePlayerId = nil
        trackedDashboardId = nil
        generation = nil
        sessionTrackingAvailable = nil
        delegate?.routerHideDashboard()
    }

    /// Full reset without delegate effects (app-level teardown).
    public func reset() {
        activeKey = nil
        activeType = nil
        activePlayerId = nil
        trackedDashboardId = nil
        generation = nil
        sessionTrackingAvailable = nil
    }

    // MARK: - Private

    private func handleShow(_ intent: LaunchIntent) {
        if let activeKey, activeKey == intent.idempotencyKey {
            // Idempotent redelivery: keep the active session, ignore the new
            // target's guest code; adopt a changed dashboard endpoint id.
            Log.dashboard.debug("Idempotent launch intent; keeping session")
            trackedDashboardId = intent.dashboardId
            return
        }
        let newGeneration = UUID()
        generation = newGeneration
        activeKey = intent.idempotencyKey
        activeType = intent.type
        activePlayerId = intent.playerId
        trackedDashboardId = intent.dashboardId
        sessionTrackingAvailable = nil
        Log.dashboard.info("Showing dashboard: \(intent.redactedDescription)")
        delegate?.routerShowDashboard(intent, generation: newGeneration)
    }
}
