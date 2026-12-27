import Foundation

/// Organization usage (text models) and billed cost from OpenAI's Usage and Costs APIs. Needs an admin key.
/// https://developers.openai.com/api/reference/resources/organization
public struct OpenAIAdminAdapter: UsageAdapter {
    public let source = UsageSource.openAIAdmin
    public let minimumInterval: TimeInterval = 15 * 60
    let secrets: any SecretReading
    let http: HTTPClient
    static let base = "https://api.openai.com/v1/organization/"

    public init(secrets: any SecretReading, http: HTTPClient = .live) { self.secrets = secrets; self.http = http }

    public func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState {
        guard let key = try secrets.read(.openAIAdminKey), !key.isEmpty else { return .notConfigured }
        let start = try FetchWindow.start(store: store, source: source, now: now)
        do {
            let usage: [Bucket<Usage>] = try await pages("usage/completions", group: "model", start: start, key: key)
            let costs: [Bucket<Cost>] = try await pages("costs", group: "line_item", start: start, key: key)
            try store.save(.init(records: usage.flatMap { b in b.results.map { $0.record(day: b.day) } }))
            try store.replaceBilled(costs.flatMap { b in b.results.compactMap { $0.billed(day: b.day) } }, source: source, from: Days.key(start, in: Days.utc))
        } catch let f as HTTPFailure { throw f.explained(denied: "This is not an admin key") }
        return .connected
    }

    private func pages<R: Decodable & Sendable>(_ path: String, group: String, start: Date, key: String) async throws -> [Bucket<R>] {
        var out: [Bucket<R>] = [], page: String?
        repeat {
            var q = [URLQueryItem(name: "start_time", value: String(Int(start.timeIntervalSince1970))), .init(name: "bucket_width", value: "1d"),
                     .init(name: "limit", value: "31"), .init(name: "group_by", value: group)]
            if let page { q.append(.init(name: "page", value: page)) }
            let r = try await http.get(Self.base + path, query: q, headers: ["Authorization": "Bearer \(key)"], as: Page<R>.self)
            out += r.data
            guard r.has_more, let next = r.next_page, next != page else { break }
            page = next
        } while true
        return out
    }

    struct Page<R: Decodable & Sendable>: Decodable { var data: [Bucket<R>]; var has_more: Bool; var next_page: String? }
    struct Bucket<R: Decodable & Sendable>: Decodable, Sendable {
        var start_time: Double; var results: [R]
        var day: String { Days.key(Date(timeIntervalSince1970: start_time), in: Days.utc) }
    }
    struct Usage: Decodable, Sendable {
        var model: String?, input_tokens: Int?, input_cached_tokens: Int?, input_cache_write_tokens: Int?, output_tokens: Int?, num_model_requests: Int?
        func record(day: String) -> UsageRecord {
            let model = model ?? "No model", cached = input_cached_tokens ?? 0, write = input_cache_write_tokens ?? 0
            // `input_tokens` includes cached and cache-write tokens.
            return UsageRecord(source: .openAIAdmin, key: "\(day)|\(model)", timestamp: Days.date(day, in: Days.utc) ?? .distantPast, day: day, model: model,
                               tokens: .init(input: max(0, (input_tokens ?? 0) - cached - write), cacheWrite5m: write, cacheRead: cached, output: output_tokens ?? 0),
                               requests: num_model_requests ?? 0)
        }
    }
    struct Cost: Decodable, Sendable {
        struct Amount: Decodable, Sendable {
            var value: Double, currency: String
            enum CodingKeys: CodingKey { case value, currency }
            /// Documented as a number. Decimal text is accepted too, so a cost is never lost to its notation.
            init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                currency = try c.decode(String.self, forKey: .currency)
                if let n = try? c.decode(Double.self, forKey: .value) { value = n; return }
                guard let n = Double(try c.decode(String.self, forKey: .value)) else {
                    throw DecodingError.dataCorruptedError(forKey: .value, in: c, debugDescription: "Not a number")
                }
                value = n
            }
        }
        var amount: Amount?, line_item: String?
        func billed(day: String) -> BilledCost? {
            amount.map { BilledCost(source: .openAIAdmin, day: day, item: line_item ?? "Other", amount: $0.value, currency: $0.currency.uppercased()) }
        }
    }
}
