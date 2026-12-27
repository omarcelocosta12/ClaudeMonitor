import Foundation

/// Prepaid balance of a service that reports only what is left. One read-only request with the user's key, which spends nothing.
/// - OpenRouter: https://openrouter.ai/docs/api/api-reference/credits/get-credits
/// - DeepSeek: https://api-docs.deepseek.com/api/get-user-balance
/// - Kimi: https://platform.kimi.ai/docs/api/balance
/// - Runway: https://docs.dev.runwayml.com/api (GET /v1/organization)
public struct BalanceAdapter: UsageAdapter {
    public enum Service: CaseIterable, Sendable { case openRouter, deepSeek, kimi, runway }
    let service: Service
    public let minimumInterval: TimeInterval = 15 * 60
    let secrets: any SecretReading
    let http: HTTPClient

    public init(_ service: Service, secrets: any SecretReading, http: HTTPClient = .live) { self.service = service; self.secrets = secrets; self.http = http }

    public var source: UsageSource {
        switch service { case .openRouter: .openRouter; case .deepSeek: .deepSeek; case .kimi: .kimi; case .runway: .runway }
    }
    private var secret: Secret {
        switch service { case .openRouter: .openRouterKey; case .deepSeek: .deepSeekKey; case .kimi: .kimiKey; case .runway: .runwayKey }
    }

    public func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState {
        guard let key = try secrets.read(secret), !key.isEmpty else { return .notConfigured }
        let found: [(amount: Double, currency: String?)]
        do { found = try await read(["Authorization": "Bearer \(key)"]) }
        catch let f as HTTPFailure { throw f.explained(denied: "The key cannot read the balance") }
        try store.replaceBalances(found.map { Balance(source: source, amount: $0.amount, currency: $0.currency, capturedAt: now) }, source: source)
        return found.isEmpty ? .noData("The account does not report a balance.") : .connected
    }

    private func read(_ auth: [String: String]) async throws -> [(Double, String?)] {
        switch service {
        case .openRouter:
            let r = try await http.get("https://openrouter.ai/api/v1/credits", query: [], headers: auth, as: OpenRouter.self)
            return [(r.data.total_credits - r.data.total_usage, "USD")]
        case .deepSeek:
            let r = try await http.get("https://api.deepseek.com/user/balance", query: [], headers: auth, as: DeepSeek.self)
            return try r.balance_infos.map {
                guard let v = Double($0.total_balance) else { throw AdapterError("The server replied in an unexpected format.") }
                return (v, $0.currency.uppercased())
            }
        case .kimi:
            let r = try await http.get("https://api.moonshot.ai/v1/users/me/balance", query: [], headers: auth, as: Kimi.self)
            return [(r.data.available_balance, "USD")]
        case .runway:
            let r = try await http.get("https://api.dev.runwayml.com/v1/organization", query: [], headers: auth.merging(["X-Runway-Version": "2024-11-06"]) { a, _ in a }, as: Runway.self)
            return [(r.creditBalance, nil)]
        }
    }

    struct OpenRouter: Decodable { struct Credits: Decodable { var total_credits: Double, total_usage: Double }; var data: Credits }
    struct DeepSeek: Decodable { struct Info: Decodable { var currency: String, total_balance: String }; var balance_infos: [Info] }
    struct Kimi: Decodable { struct Info: Decodable { var available_balance: Double }; var data: Info }
    struct Runway: Decodable { var creditBalance: Double }
}
