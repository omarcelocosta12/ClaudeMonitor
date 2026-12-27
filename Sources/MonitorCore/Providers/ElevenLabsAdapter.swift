import Foundation

/// Credit allowance of an ElevenLabs subscription. Reads one endpoint and never generates anything, so it spends no credits.
/// https://elevenlabs.io/docs/api-reference/user/subscription/get
public struct ElevenLabsAdapter: UsageAdapter {
    public let source = UsageSource.elevenLabs
    public let minimumInterval: TimeInterval = 15 * 60
    let secrets: any SecretReading
    let http: HTTPClient

    public init(secrets: any SecretReading, http: HTTPClient = .live) { self.secrets = secrets; self.http = http }

    public func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState {
        guard let key = try secrets.read(.elevenLabsKey), !key.isEmpty else { return .notConfigured }
        let s: Subscription
        do {
            s = try await http.get("https://api.elevenlabs.io/v1/user/subscription", query: [], headers: ["xi-api-key": key], as: Subscription.self)
        } catch let f as HTTPFailure {
            // A restricted key can be refused with either status.
            throw f.status == 401 ? AdapterError("The key was refused, or it cannot read the user.") : f.explained(denied: "The key needs permission to read the user.")
        }
        // Without an allowance there is nothing to take a percentage of.
        guard s.character_limit > 0 else { return .noData("The plan does not report credits.") }
        try store.save(.init(limits: [LimitReading(
            source: source, kind: "credits", window: .other("Credits"), percent: Double(s.character_count) / Double(s.character_limit) * 100,
            resetsAt: s.next_character_count_reset_unix.map { Date(timeIntervalSince1970: $0) }, capturedAt: now,
            amount: .init(used: s.character_count, total: s.character_limit))]))
        // A running total for the billing period, so each reading replaces the one before.
        let extra = s.current_overage.flatMap { o in o.value.map { BilledCost(source: source, day: Days.key(now, in: Days.utc), item: "Beyond the plan", amount: $0, currency: o.currency.uppercased()) } }
        try store.replaceBilled([extra].compactMap { $0 }.filter { $0.amount > 0 }, source: source, from: "")
        return .connected
    }

    /// The API still says "characters" for what the product calls credits.
    struct Subscription: Decodable { var character_count: Int, character_limit: Int, next_character_count_reset_unix: Double?, current_overage: Price? }
    struct Price: Decodable {
        var value: Double?, currency: String
        enum CodingKeys: CodingKey { case amount, currency }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            currency = try c.decode(String.self, forKey: .currency)
            value = (try? c.decode(Double.self, forKey: .amount)) ?? (try? c.decode(String.self, forKey: .amount)).flatMap(Double.init)
        }
    }
}
