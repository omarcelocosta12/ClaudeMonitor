import Foundation
import Security
import Synchronization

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

/// Credentials in the login Keychain. They are stored nowhere else: not in preferences, the database or logs.
///
/// macOS ties a saved key to the exact build that saved it, unless the app has an Apple signature. A new build therefore
/// needs the user's permission. Reading in the background never asks for it: `read` fails with `needsAccess`, and only
/// `requestAccess`, from a button, may show the macOS dialog. A key that was read stays in memory until the app closes.
public final class KeychainStore: SecretReading {
    /// Reads an item. The flag says whether macOS may ask the user.
    typealias Copy = @Sendable (_ query: Secret, _ mayAsk: Bool) -> (OSStatus, Data?)
    static let needsAccess = AdapterError(ConnectionState.keyAccessMessage)

    private struct State { var known: [Secret: String] = [:]; var isAsking = false }
    private let state = Mutex(State())
    private let service: String
    private let copy: Copy

    /// Keeps the app's first identifier, so saved keys survive the change of name.
    public convenience init(service: String = "app.claudemonitor.mac") {
        self.init(service: service) { secret, mayAsk in
            var q = Self.query(service, secret)
            q[kSecReturnData] = true
            q[kSecMatchLimit] = kSecMatchLimitOne
            // The switch covers the whole process, so it is off only for the duration of a silent read.
            if !mayAsk { SecKeychainSetUserInteractionAllowed(false) }
            defer { if !mayAsk { SecKeychainSetUserInteractionAllowed(true) } }
            var out: CFTypeRef?
            let status = SecItemCopyMatching(q as CFDictionary, &out)
            return (status, out as? Data)
        }
    }
    init(service: String, copy: @escaping Copy) { self.service = service; self.copy = copy }

    private static func query(_ service: String, _ secret: Secret) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: secret.rawValue]
    }
    private func query(_ secret: Secret) -> [CFString: Any] { Self.query(service, secret) }

    /// Never shows a dialog.
    public func read(_ secret: Secret) throws -> String? {
        try state.withLock { s in
            if let value = s.known[secret] { return value }
            // While a dialog is open, a silent read would switch it off.
            guard !s.isAsking else { throw Self.needsAccess }
            let value = try Self.value(copy(secret, false))
            s.known[secret] = value
            return value
        }
    }

    /// Lets macOS ask the user. Call it only from a button, and off the main thread: it waits for the answer.
    public func requestAccess(to secret: Secret) throws {
        let mayStart = state.withLock { s in defer { s.isAsking = true }; return !s.isAsking }
        guard mayStart else { return }
        let answer = copy(secret, true)
        try state.withLock { s in
            s.isAsking = false
            s.known[secret] = try Self.value(answer)
        }
    }

    private static func value(_ answer: (OSStatus, Data?)) throws -> String? {
        switch answer.0 {
        case errSecSuccess: answer.1.flatMap { String(data: $0, encoding: .utf8) }
        case errSecItemNotFound: nil
        default: throw needsAccess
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
        state.withLock { $0.known[secret] = value }
    }

    public func delete(_ secret: Secret) throws {
        let status = SecItemDelete(query(secret) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AdapterError("The key could not be removed from Keychain.") }
        state.withLock { $0.known[secret] = nil }
    }

    /// Whether a credential exists, without reading it (and so without a Keychain prompt).
    public func contains(_ secret: Secret) -> Bool { SecItemCopyMatching(query(secret) as CFDictionary, nil) == errSecSuccess }
}
