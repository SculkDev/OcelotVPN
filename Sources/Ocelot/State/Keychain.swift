import Foundation
import Security

/// Profile secrets, stored per profile id in the login keychain.
enum Keychain {
    enum Kind: String {
        case password = "password"
        case tokenSecret = "token-secret"
    }

    private static let service = "org.openconnect.Ocelot"

    private static func account(_ id: UUID, _ kind: Kind) -> String {
        "\(id.uuidString)/\(kind.rawValue)"
    }

    static func set(_ value: String?, for id: UUID, kind: Kind) {
        guard let value, !value.isEmpty else {
            remove(id, kind: kind)
            return
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(id, kind),
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrLabel as String: "Ocelot VPN (\(kind.rawValue))",
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert.merge(attributes) { current, _ in current }
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            SecItemAdd(insert as CFDictionary, nil)
        }
    }

    static func get(_ id: UUID, kind: Kind) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(id, kind),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func remove(_ id: UUID, kind: Kind) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(id, kind),
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func removeAll(for id: UUID) {
        remove(id, kind: .password)
        remove(id, kind: .tokenSecret)
    }
}
