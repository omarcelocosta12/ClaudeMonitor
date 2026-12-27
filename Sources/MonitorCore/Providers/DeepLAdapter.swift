import Foundation

/// Characters used in the current DeepL API period. https://developers.deepl.com/api-reference/usage-and-quota/check-usage-and-limits
public struct DeepLAdapter: UsageAdapter {
    public let source = UsageSource.deepL
    public let minimumInterval: TimeInterval = 15 * 60
    let secrets: any SecretReading
    let http: HTTPClient
    /// What DeepL reports when the account has no limit.
    static let unlimited = 1_000_000_000_000

    public init(secrets: any SecretReading, http: HTTPClient = .live) { self.secrets = secrets; self.http = http }

    public func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState {
        guard let key = try secrets.read(.deepLKey), !key.isEmpty else { return .notConfigured }
        // Keys of the free plan end in ":fx" and have a server of their own.
        let host = key.hasSuffix(":fx") ? "api-free.deepl.com" : "api.deepl.com"
        let u: Usage
        do { u = try await http.get("https://\(host)/v2/usage", query: [], headers: ["Authorization": "DeepL-Auth-Key \(key)"], as: Usage.self) }
        catch let f as HTTPFailure { throw f.explained(denied: "Key rejected") }
        guard u.character_limit > 0, u.character_limit < Self.unlimited else { return .noData("This account has no character limit, so there is no share to show.") }
        try store.save(.init(limits: [LimitReading(
            source: source, kind: "characters", window: .other("Characters"), percent: Double(u.character_count) / Double(u.character_limit) * 100,
            resetsAt: u.end_time.flatMap { try? Date($0, strategy: .iso8601) }, capturedAt: now, amount: .init(used: u.character_count, total: u.character_limit))]))
        return .connected
    }

    struct Usage: Decodable { var character_count: Int, character_limit: Int, end_time: String? }
}
