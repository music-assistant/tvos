import Foundation

/// Transport commands (`players/cmd/*`) addressed to a single player.
///
/// A thin, stateless wrapper over any `MACommandSending` connection (a raw
/// `MAWebSocketClient` or a managed `MASession`). It only shapes the command
/// names and argument payloads; capability checks and optimistic UI belong to
/// the caller. `queue_id == player_id` in Music Assistant, so the id of a
/// displayed queue is a valid target for all of these commands — the server
/// redirects to the active queue or group leader where needed.
public struct PlayerControls: Sendable {
    private let connection: any MACommandSending

    /// Create a control surface bound to one connection.
    ///
    /// :param connection: The authenticated connection commands are sent over.
    public init(connection: any MACommandSending) {
        self.connection = connection
    }

    /// Toggle play/pause on the player (`players/cmd/play_pause`).
    ///
    /// :param playerId: The player (or displayed queue) to control.
    public func playPause(playerId: String) async throws {
        _ = try await connection.rawRequest(
            "players/cmd/play_pause", args: ["player_id": .string(playerId)]
        )
    }

    /// Stop playback on the player (`players/cmd/stop`).
    ///
    /// Used for live/radio streams and other sources that terminate rather than
    /// pause; the server tears the stream down and the queue keeps its item.
    ///
    /// :param playerId: The player (or displayed queue) to control.
    public func stop(playerId: String) async throws {
        _ = try await connection.rawRequest(
            "players/cmd/stop", args: ["player_id": .string(playerId)]
        )
    }

    /// Skip to the next track (`players/cmd/next`).
    ///
    /// :param playerId: The player (or displayed queue) to control.
    public func next(playerId: String) async throws {
        _ = try await connection.rawRequest(
            "players/cmd/next", args: ["player_id": .string(playerId)]
        )
    }

    /// Go back to the previous track (`players/cmd/previous`).
    ///
    /// The server restarts the current track when more than a few seconds have
    /// been played, matching the other Music Assistant frontends.
    ///
    /// :param playerId: The player (or displayed queue) to control.
    public func previous(playerId: String) async throws {
        _ = try await connection.rawRequest(
            "players/cmd/previous", args: ["player_id": .string(playerId)]
        )
    }

    /// Seek within the currently playing item (`players/cmd/seek`).
    ///
    /// :param playerId: The player (or displayed queue) to control.
    /// :param position: Absolute target position in seconds; the server takes
    ///   whole seconds, fractional values are rounded.
    public func seek(playerId: String, position: Double) async throws {
        _ = try await connection.rawRequest(
            "players/cmd/seek",
            args: [
                "player_id": .string(playerId),
                "position": .int(Int(position.rounded())),
            ]
        )
    }
}
