import Foundation

/// Durable token storage keyed by a Music Assistant `server_id`.
///
/// The package defines only the contract; platform apps provide the secure
/// implementation (e.g. Keychain on Apple platforms). Tokens must never be
/// stored in plain preference stores and never logged.
public protocol TokenStore: Sendable {
    /// The stored token for a server, if any.
    func token(forServer serverId: String) -> String?
    /// Store (or replace) the token for a server.
    func setToken(_ token: String, forServer serverId: String)
    /// Remove the stored token for a server.
    func removeToken(forServer serverId: String)
}

/// In-memory `TokenStore` for tests and previews.
public final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [String: String] = [:]

    public init(tokens: [String: String] = [:]) {
        self.tokens = tokens
    }

    public func token(forServer serverId: String) -> String? {
        lock.withLock { tokens[serverId] }
    }

    public func setToken(_ token: String, forServer serverId: String) {
        lock.withLock { tokens[serverId] = token }
    }

    public func removeToken(forServer serverId: String) {
        _ = lock.withLock { tokens.removeValue(forKey: serverId) }
    }
}
