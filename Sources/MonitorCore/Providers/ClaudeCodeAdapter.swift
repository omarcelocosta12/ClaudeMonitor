import Foundation

/// Token usage from the transcripts Claude Code (CLI and desktop) keeps on this Mac.
/// Only counts, model and timestamps are kept. Message content is never stored.
public struct ClaudeCodeAdapter: UsageAdapter {
    public let source = UsageSource.claudeCode
    public let minimumInterval: TimeInterval = 0
    let roots: [URL]

    public init(roots: [URL]? = nil) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.roots = roots ?? [home.appending(path: ".claude/projects"), home.appending(path: ".config/claude/projects")]
    }

    public func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState {
        try store.applyPricing(version: ClaudePricing.version, price: ClaudePricing.estimate)
        let files = FileSweep.files(under: roots) { $0.pathExtension == "jsonl" }
        let changes = FileSweep.changes(files, known: try store.cursors())
        let failures = try await FileSweep.run(changes, store: store, parse: Self.parse)
        if failures > 0, failures == changes.count { throw AdapterError("Sem permissão para ler os registos do Claude Code.") }
        if files.isEmpty, try store.recordCount(source) == 0 { return .noData("Sem sessões do Claude Code") }
        return .connected
    }

    static func parse(_ change: FileSweep.Change) throws -> ([UsageRecord], [LimitReading], FileCursor) {
        // The same response repeats across lines; keep one per key to spare the database.
        var found: [String: UsageRecord] = [:]
        let decoder = JSONDecoder()
        var cursor = change.cursor
        cursor.offset = try LineReader.read(change.url, from: cursor.offset, containing: ["\"usage\""]) { line in
            guard let r = record(from: line, decoder: decoder) else { return }
            if let old = found[r.key] {
                guard r.tokens.output >= old.tokens.output else { return }
                var merged = r
                merged.timestamp = old.timestamp
                merged.day = old.day
                found[r.key] = merged
            } else { found[r.key] = r }
        }
        return (Array(found.values), [], cursor)
    }

    static func record(from line: Data, decoder: JSONDecoder = JSONDecoder(), zone: TimeZone = .current) -> UsageRecord? {
        guard let e = try? decoder.decode(Line.self, from: line), e.type == "assistant", let m = e.message, let u = m.usage,
              let id = m.id, let model = m.model, model != "<synthetic>", let date = ISO8601.parse(e.timestamp ?? "") else { return nil }
        let total = u.cache_creation_input_tokens ?? 0
        // Older versions report only the total, which was always the 5-minute cache.
        let oneHour = u.cache_creation?.ephemeral_1h_input_tokens ?? 0
        let fiveMin = u.cache_creation?.ephemeral_5m_input_tokens ?? max(0, total - oneHour)
        var r = UsageRecord(source: .claudeCode, key: "\(id):\(e.requestId ?? "")", timestamp: date, day: Days.key(date, in: zone), model: model,
                            tokens: .init(input: u.input_tokens ?? 0, cacheWrite5m: fiveMin, cacheWrite1h: oneHour,
                                          cacheRead: u.cache_read_input_tokens ?? 0, output: u.output_tokens ?? 0),
                            webSearches: u.server_tool_use?.web_search_requests ?? 0, speed: u.speed, geo: u.inference_geo,
                            isSidechain: e.isSidechain ?? false)
        r.estimatedCost = ClaudePricing.estimate(r)
        return r
    }

    private struct Line: Decodable {
        var type: String?, timestamp: String?, requestId: String?, isSidechain: Bool?, message: Message?
    }
    private struct Message: Decodable { var id: String?, model: String?, usage: Usage? }
    private struct Usage: Decodable {
        var input_tokens: Int?, output_tokens: Int?, cache_creation_input_tokens: Int?, cache_read_input_tokens: Int?
        var cache_creation: Creation?, server_tool_use: Tools?, speed: String?, inference_geo: String?
    }
    private struct Creation: Decodable { var ephemeral_1h_input_tokens: Int?, ephemeral_5m_input_tokens: Int? }
    private struct Tools: Decodable { var web_search_requests: Int? }
}
