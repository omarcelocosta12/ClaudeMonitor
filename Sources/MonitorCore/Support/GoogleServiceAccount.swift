import Foundation
import Security

/// The key of a Google Cloud service account: an identity of its own, with only the roles it is given.
public struct GoogleServiceAccount: Codable, Sendable {
    var project_id: String, client_email: String, private_key: String, private_key_id: String?
    static let tokenURL = "https://oauth2.googleapis.com/token"

    /// Reads a key file. Throws words for the user when it is something else.
    public init(_ data: Data) throws {
        struct Kind: Decodable { var type: String? }
        guard let read = try? JSONDecoder().decode(Self.self, from: data) else { throw AdapterError("This is not the JSON key of a Google Cloud service account.") }
        if let kind = (try? JSONDecoder().decode(Kind.self, from: data))?.type, kind != "service_account" { throw AdapterError("This is not the JSON key of a Google Cloud service account.") }
        guard read.project_id.wholeMatch(of: /[a-z0-9.:-]+/) != nil else { throw AdapterError("The project in this key is not valid.") }
        self = read
        _ = try signingKey()
    }

    /// Only the fields the app uses, for the Keychain.
    public func forKeychain() throws -> String { String(decoding: try JSONEncoder().encode(self), as: UTF8.self) }

    /// A signed request for a short-lived token. https://developers.google.com/identity/protocols/oauth2/service-account#authorizingrequests
    func assertion(scope: String, now: Date) throws -> String {
        let issued = Int(now.timeIntervalSince1970)
        var header: [String: Any] = ["alg": "RS256", "typ": "JWT"]
        header["kid"] = private_key_id
        let claims: [String: Any] = ["iss": client_email, "scope": scope, "aud": Self.tokenURL, "iat": issued, "exp": issued + 600]
        let text = try [header, claims].map { Self.base64URL(try JSONSerialization.data(withJSONObject: $0, options: .sortedKeys)) }.joined(separator: ".")
        guard let signature = SecKeyCreateSignature(try signingKey(), .rsaSignatureMessagePKCS1v15SHA256, Data(text.utf8) as CFData, nil) as Data? else { throw AdapterError("The key could not sign the request.") }
        return text + "." + Self.base64URL(signature)
    }

    func signingKey() throws -> SecKey {
        var format = SecExternalFormat.formatUnknown, type = SecExternalItemType.itemTypePrivateKey, items: CFArray?
        // No keychain given, so the key is read into memory and stored nowhere.
        guard SecItemImport(Data(private_key.utf8) as CFData, nil, &format, &type, [], nil, nil, &items) == errSecSuccess,
              let item = (items as? [AnyObject])?.first, CFGetTypeID(item) == SecKeyGetTypeID() else { throw AdapterError("The private key in this file could not be read.") }
        return item as! SecKey
    }

    static func base64URL(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
