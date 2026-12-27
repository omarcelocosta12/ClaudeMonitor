import Foundation
import Security

public enum Secret: String, CaseIterable, Sendable {
    case anthropicAdminKey = "anthropic-admin-key"
    case openAIAdminKey = "openai-admin-key"
    case elevenLabsKey = "elevenlabs-key"
    case openRouterKey = "openrouter-key"
    case deepSeekKey = "deepseek-key"
    case kimiKey = "kimi-key"
    case deepLKey = "deepl-key"
    case runwayKey = "runway-key"
    /// The key of a read-only Google Cloud service account.
    case geminiAPIKey = "google-monitoring-key"
}

public protocol SecretReading: Sendable {
    func read(_ secret: Secret) throws -> String?
}

/// Credentials in the login Keychain. They exist nowhere else: not in preferences, the database or logs.
public struct KeychainStore: SecretReading {
    private let service: String
    /// Keeps the app's first identifier, so saved keys survive the change of name.
    public init(service: String = "app.claudemonitor.mac") { self.service = service }

    private func query(_ secret: Secret) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: secret.rawValue]
    }

    public func read(_ secret: Secret) throws -> String? {
        var q = query(secret)
        q[kSecReturnData] = true
        q[kSecMatchLimit] = kSecMatchLimitOne
        var out: CFTypeRef?
        switch SecItemCopyMatching(q as CFDictionary, &out) {
        case errSecSuccess: return (out as? Data).flatMap { String(data: $0, encoding: .utf8) }
        case errSecItemNotFound: return nil
        default: throw AdapterError("Keychain denied access to the key.")
        }
    }

    public func save(_ value: String, for secret: Secret) throws {
        let data = Data(value.utf8)
        var status = SecItemUpdate(query(secret) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(secret)
            q[kSecValueData] = data
            q[kSecAttrLabel] = "Infinity Monitor"
            q[kSecAttrSynchronizable] = false
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AdapterError("The key could not be saved to Keychain.") }
    }

    public func delete(_ secret: Secret) throws {
        let status = SecItemDelete(query(secret) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AdapterError("The key could not be removed from Keychain.") }
    }

    /// Whether a credential exists, without reading it (and so without a Keychain prompt).
    public func contains(_ secret: Secret) -> Bool { SecItemCopyMatching(query(secret) as CFDictionary, nil) == errSecSuccess }
}
