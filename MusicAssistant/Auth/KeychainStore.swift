import Foundation
import Security

/// Durable token storage keyed by server_id. Tokens never touch UserDefaults
/// and are never logged.
public protocol TokenStore: Sendable {
    func token(forServer serverId: String) -> String?
    func setToken(_ token: String, forServer serverId: String)
    func removeToken(forServer serverId: String)
}

/// Keychain-backed store (kSecClassGenericPassword, one item per server_id).
public struct KeychainTokenStore: TokenStore {
    let service: String

    public init(service: String = "io.music-assistant.tvos.server-tokens") {
        self.service = service
    }

    public func token(forServer serverId: String) -> String? {
        var query = baseQuery(serverId: serverId)
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setToken(_ token: String, forServer serverId: String) {
        guard let data = token.data(using: .utf8) else { return }
        var query = baseQuery(serverId: serverId)
        let attributes: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(query as CFDictionary, nil)
        }
    }

    public func removeToken(forServer serverId: String) {
        let query = baseQuery(serverId: serverId)
        SecItemDelete(query as CFDictionary)
    }

    private func baseQuery(serverId: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverId,
        ]
    }
}

/// In-memory store for tests and previews.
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
