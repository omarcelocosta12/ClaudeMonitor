import Foundation

/// Organization usage and billed cost from Anthropic's Usage and Cost API. Needs an Admin API key.
/// https://platform.claude.com/docs/en/manage-claude/usage-cost-api
public struct AnthropicAdminAdapter: UsageAdapter {
    public let source = UsageSource.claudeAdmin
    public let minimumInterval: TimeInterval = 15 * 60
    let secrets: any SecretReading
    let http: HTTPClient
    static let base = "https://api.anthropic.com/v1/organizations/"

    public init(secrets: any SecretReading, http: HTTPClient = .live) { self.secrets = secrets; self.http = http }

    public func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState {
        guard let key = try secrets.read(.anthropicAdminKey), !key.isEmpty else { return .notConfigured }
        let start = try FetchWindow.start(store: store, source: source, now: now)
        do {
            let usage: [UsageRow] = try await pages("usage_report/messages", group: "model", start: start, key: key)
            let costs: [CostRow] = try await pages("cost_report", group: "description", start: start, key: key)
            try store.save(.init(records: usage.map(\.record)))
            try store.replaceBilled(costs.compactMap(\.billed), source: source, from: Days.key(start, in: Days.utc))
        } catch let f as HTTPFailure { throw f.explained(denied: "A chave não é de administração") }
        return .connected
    }

    private func pages<Result: Decodable & Sendable>(_ path: String, group: String, start: Date, key: String) async throws -> [Dated<Result>] {
        var out: [Dated<Result>] = [], page: String?
        repeat {
            var q = [URLQueryItem(name: "starting_at", value: ISO8601.string(start)), .init(name: "bucket_width", value: "1d"),
                     .init(name: "limit", value: "31"), .init(name: "group_by[]", value: group)]
            if let page { q.append(.init(name: "page", value: page)) }
            let r = try await http.get(Self.base + path, query: q, headers: ["x-api-key": key, "anthropic-version": "2026-10-21"], as: Page<Result>.self)
            out += r.data.flatMap { b in b.results.map { Dated(day: String(b.starting_at.prefix(10)), result: $0) } }
            guard r.has_more, let next = r.next_page, next != page else { break }
            page = next
        } while true
        return out
    }

    struct Dated<R: Sendable>: Sendable { var day: String; var result: R }
    typealias UsageRow = Dated<Usage>
    typealias CostRow = Dated<Cost>
    struct Page<R: Decodable>: Decodable {
        struct Bucket: Decodable { var starting_at: String; var results: [R] }
        var data: [Bucket]; var has_more: Bool; var next_page: String?
    }
    struct Usage: Decodable, Sendable {
        struct Creation: Decodable, Sendable { var ephemeral_1h_input_tokens: Int?, ephemeral_5m_input_tokens: Int? }
        struct Tools: Decodable, Sendable { var web_search_requests: Int? }
        var model: String?, uncached_input_tokens: Int?, cache_read_input_tokens: Int?, output_tokens: Int?
        var cache_creation: Creation?, server_tool_use: Tools?
    }
    struct Cost: Decodable, Sendable { var amount: String, currency: String, description: String? }
}

private extension AnthropicAdminAdapter.Dated where R == AnthropicAdminAdapter.Usage {
    var record: UsageRecord {
        let model = result.model ?? "Sem modelo"
        // The report counts tokens, not requests.
        return UsageRecord(source: .claudeAdmin, key: "\(day)|\(model)", timestamp: Days.date(day, in: Days.utc) ?? .distantPast, day: day, model: model,
                           tokens: .init(input: result.uncached_input_tokens ?? 0, cacheWrite5m: result.cache_creation?.ephemeral_5m_input_tokens ?? 0,
                                         cacheWrite1h: result.cache_creation?.ephemeral_1h_input_tokens ?? 0, cacheRead: result.cache_read_input_tokens ?? 0,
                                         output: result.output_tokens ?? 0),
                           webSearches: result.server_tool_use?.web_search_requests ?? 0, requests: 0)
    }
}

private extension AnthropicAdminAdapter.Dated where R == AnthropicAdminAdapter.Cost {
    /// Amounts arrive as decimal strings in cents.
    var billed: BilledCost? {
        guard let cents = Decimal(string: result.amount, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return BilledCost(source: .claudeAdmin, day: day, item: result.description ?? "Outros", amount: NSDecimalNumber(decimal: cents / 100).doubleValue, currency: result.currency.uppercased())
    }
}
