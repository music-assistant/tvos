import Foundation
import MusicAssistantKit
import Security

/// Keychain-backed TokenStore (kSecClassGenericPassword, one item per server_id).
/// Tokens never touch UserDefaults and are never logged.
struct KeychainTokenStore: TokenStore {
    let service: String

    init(service: String = "io.music-assistant.tvos.server-tokens") {
        self.service = service
    }

    func token(forServer serverId: String) -> String? {
        var query = baseQuery(serverId: serverId)
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func setToken(_ token: String, forServer serverId: String) {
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

    func removeToken(forServer serverId: String) {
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
