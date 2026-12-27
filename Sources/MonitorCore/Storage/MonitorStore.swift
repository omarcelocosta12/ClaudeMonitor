import Foundation
import GRDB

public struct FileCursor: Equatable, Sendable {
    public var path: String
    public var offset: UInt64
    public var fileID: UInt64
    public var modified: Double
    /// Parser context that must survive between reads, such as the model named earlier in the file.
    public var state: String?
    public init(path: String, offset: UInt64, fileID: UInt64, modified: Double, state: String? = nil) {
        self.path = path; self.offset = offset; self.fileID = fileID; self.modified = modified; self.state = state
    }
}

/// Local SQLite storage. Holds counts, prices and limits. Never message content, never credentials.
public final class MonitorStore: Sendable {
    private let db: any DatabaseWriter
    public let url: URL?

    /// The folder keeps the app's first name, ClaudeMonitor, so nobody loses their history.
    public static func defaultURL() throws -> URL {
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "ClaudeMonitor", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return dir.appending(path: "monitor.sqlite")
    }

    public init(url: URL) throws {
        self.url = url
        db = try DatabasePool(path: url.path)
        try Self.migrator.migrate(db)
    }

    public init(inMemory: Void) throws {
        url = nil
        db = try DatabaseQueue()
        try Self.migrator.migrate(db)
    }

    private static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE usage (
                    source TEXT NOT NULL, key TEXT NOT NULL, ts REAL NOT NULL, day TEXT NOT NULL, model TEXT NOT NULL,
                    input INTEGER NOT NULL, cw5 INTEGER NOT NULL, cw1 INTEGER NOT NULL, cr INTEGER NOT NULL, output INTEGER NOT NULL,
                    searches INTEGER NOT NULL, speed TEXT, geo TEXT, cost REAL, sidechain INTEGER NOT NULL, requests INTEGER NOT NULL,
                    PRIMARY KEY (source, key)) WITHOUT ROWID;
                CREATE INDEX usage_day ON usage(day, source, model);
                CREATE INDEX usage_ts ON usage(source, ts);
                CREATE TABLE billed (
                    source TEXT NOT NULL, day TEXT NOT NULL, item TEXT NOT NULL, currency TEXT NOT NULL, amount REAL NOT NULL,
                    PRIMARY KEY (source, day, item, currency)) WITHOUT ROWID;
                CREATE TABLE limits (
                    source TEXT NOT NULL, kind TEXT NOT NULL, captured REAL NOT NULL, type TEXT NOT NULL, name TEXT,
                    percent REAL NOT NULL, resets REAL, PRIMARY KEY (source, kind, captured)) WITHOUT ROWID;
                CREATE TABLE cursor (path TEXT PRIMARY KEY, offset INTEGER NOT NULL, file_id INTEGER NOT NULL, modified REAL NOT NULL, state TEXT) WITHOUT ROWID;
                CREATE TABLE success (source TEXT PRIMARY KEY, at REAL NOT NULL) WITHOUT ROWID;
                CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
                """)
        }
        m.registerMigration("v2 amounts") { db in
            try db.execute(sql: "ALTER TABLE limits ADD COLUMN used INTEGER; ALTER TABLE limits ADD COLUMN total INTEGER;")
        }
        m.registerMigration("v3 balances") { db in
            // An empty currency means credits of the service.
            try db.execute(sql: "CREATE TABLE balance (source TEXT NOT NULL, currency TEXT NOT NULL, amount REAL NOT NULL, captured REAL NOT NULL, PRIMARY KEY (source, currency)) WITHOUT ROWID;")
        }
        return m
    }

    // MARK: Writing

    public func save(_ batch: ProviderBatch, cursors: [FileCursor] = []) throws {
        guard !(batch.records.isEmpty && batch.billed.isEmpty && batch.limits.isEmpty && cursors.isEmpty) else { return }
        try db.write { db in
            // A local response can be written more than once while it streams: the longest output is the final one,
            // and the first timestamp decides its day. API buckets are restated by the provider, so the latest wins.
            let insert = "INSERT INTO usage VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(source, key) DO UPDATE SET "
            let counts = "model=excluded.model, input=excluded.input, cw5=excluded.cw5, cw1=excluded.cw1, cr=excluded.cr, output=excluded.output, searches=excluded.searches, speed=excluded.speed, geo=excluded.geo, cost=excluded.cost, requests=excluded.requests"
            let device = try db.makeStatement(sql: insert + counts + " WHERE excluded.output >= usage.output")
            let api = try db.makeStatement(sql: insert + counts)
            for r in batch.records {
                let t = r.tokens
                try (r.source.scope == .device ? device : api).execute(arguments: [
                    r.source.rawValue, r.key, r.timestamp.timeIntervalSince1970, r.day, r.model, t.input, t.cacheWrite5m, t.cacheWrite1h,
                    t.cacheRead, t.output, r.webSearches, r.speed, r.geo, r.estimatedCost, r.isSidechain, r.requests])
            }
            for b in batch.billed {
                try db.execute(sql: "INSERT OR REPLACE INTO billed VALUES (?,?,?,?,?)", arguments: [b.source.rawValue, b.day, b.item, b.currency, b.amount])
            }
            for l in batch.limits {
                let (type, name) = l.window.stored
                try db.execute(sql: "INSERT OR REPLACE INTO limits VALUES (?,?,?,?,?,?,?,?,?)",
                               arguments: [l.source.rawValue, l.kind, l.capturedAt.timeIntervalSince1970, type, name, l.percent, l.resetsAt?.timeIntervalSince1970, l.amount?.used, l.amount?.total])
            }
            for c in cursors {
                try db.execute(sql: "INSERT OR REPLACE INTO cursor VALUES (?,?,?,?,?)",
                               arguments: [c.path, Int64(c.offset), Int64(bitPattern: c.fileID), c.modified, c.state])
            }
        }
    }

    /// Replaces the billed rows of a source from `day` on, so restated or removed items do not linger.
    public func replaceBilled(_ rows: [BilledCost], source: UsageSource, from day: String) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM billed WHERE source = ? AND day >= ?", arguments: [source.rawValue, day])
            for b in rows {
                try db.execute(sql: "INSERT INTO billed VALUES (?,?,?,?,?) ON CONFLICT DO UPDATE SET amount = amount + excluded.amount",
                               arguments: [b.source.rawValue, b.day, b.item, b.currency, b.amount])
            }
        }
    }

    /// Only the latest balance is kept.
    public func replaceBalances(_ rows: [Balance], source: UsageSource) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM balance WHERE source = ?", arguments: [source.rawValue])
            for b in rows {
                try db.execute(sql: "INSERT OR REPLACE INTO balance VALUES (?,?,?,?)", arguments: [source.rawValue, b.currency ?? "", b.amount, b.capturedAt.timeIntervalSince1970])
            }
        }
    }

    public func recordSuccess(_ source: UsageSource, at date: Date) throws {
        try db.write { try $0.execute(sql: "INSERT OR REPLACE INTO success VALUES (?,?)", arguments: [source.rawValue, date.timeIntervalSince1970]) }
    }

    /// Recomputes estimates when the price table changes. Transcripts may be gone by then; the counts are not.
    public func applyPricing(version: String, price: (UsageRecord) -> Double?) throws {
        try db.write { db in
            let current = try String.fetchOne(db, sql: "SELECT value FROM meta WHERE key = 'pricing'")
            guard current != version else { return }
            let rows = try Row.fetchAll(db, sql: "SELECT * FROM usage WHERE source = ?", arguments: [UsageSource.claudeCode.rawValue])
            for row in rows {
                let r = Self.record(row)
                try db.execute(sql: "UPDATE usage SET cost = ? WHERE source = ? AND key = ?", arguments: [price(r), r.source.rawValue, r.key])
            }
            try db.execute(sql: "INSERT OR REPLACE INTO meta VALUES ('pricing', ?)", arguments: [version])
        }
    }

    public func prune(before day: String, limitsBefore: Date) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM usage WHERE day < ?", arguments: [day])
            try db.execute(sql: "DELETE FROM billed WHERE day < ?", arguments: [day])
            try db.execute(sql: "DELETE FROM limits WHERE captured < ?", arguments: [limitsBefore.timeIntervalSince1970])
        }
    }

    public func eraseAll() throws {
        try db.write { db in
            for t in ["usage", "billed", "limits", "balance", "cursor", "success", "meta"] { try db.execute(sql: "DELETE FROM \(t)") }
        }
        try db.writeWithoutTransaction { try $0.execute(sql: "VACUUM") }
    }

    public func erase(_ source: UsageSource) throws {
        try db.write { db in
            for t in ["usage", "billed", "limits", "balance", "success"] { try db.execute(sql: "DELETE FROM \(t) WHERE source = ?", arguments: [source.rawValue]) }
        }
    }

    // MARK: Reading

    public func cursors() throws -> [String: FileCursor] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM cursor").reduce(into: [:]) {
                let c = FileCursor(path: $1["path"], offset: UInt64($1["offset"] as Int64), fileID: UInt64(bitPattern: $1["file_id"] as Int64),
                                   modified: $1["modified"], state: $1["state"])
                $0[c.path] = c
            }
        }
    }

    public func lastSuccess() throws -> [UsageSource: Date] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM success").reduce(into: [:]) {
                if let s = UsageSource(rawValue: $1["source"]) { $0[s] = Date(timeIntervalSince1970: $1["at"]) }
            }
        }
    }

    public func recordCount(_ source: UsageSource) throws -> Int {
        try db.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM usage WHERE source = ?", arguments: [source.rawValue]) ?? 0 }
    }

    public func snapshot(now: Date, statuses: [UsageSource: SourceStatus]) throws -> DashboardSnapshot {
        try db.read { db in
            var s = DashboardSnapshot(generatedAt: now, statuses: statuses)
            let from = Days.last(92, endingAt: now).first ?? ""
            s.daily = try Row.fetchAll(db, sql: """
                SELECT day, source, model, SUM(input) i, SUM(cw5) c5, SUM(cw1) c1, SUM(cr) r, SUM(output) o, SUM(requests) n, COUNT(*) k,
                       COALESCE(SUM(cost), 0) cost, SUM(cost IS NULL) unpriced
                FROM usage WHERE day >= ? GROUP BY day, source, model ORDER BY day
                """, arguments: [from]).compactMap { r in
                UsageSource(rawValue: r["source"]).map {
                    DailyUsage(day: r["day"], source: $0, model: r["model"],
                               tokens: .init(input: r["i"], cacheWrite5m: r["c5"], cacheWrite1h: r["c1"], cacheRead: r["r"], output: r["o"]),
                               requests: r["n"], estimatedCost: r["cost"], unpricedRecords: r["unpriced"], records: r["k"])
                }
            }
            s.hourly = try Row.fetchAll(db, sql: """
                SELECT CAST(ts / 3600 AS INTEGER) * 3600 h, source, SUM(input) i, SUM(cw5) c5, SUM(cw1) c1, SUM(cr) r, SUM(output) o, COALESCE(SUM(cost), 0) cost
                FROM usage WHERE ts >= ? AND source IN (\(Self.deviceSources)) GROUP BY h, source
                """, arguments: [now.addingTimeInterval(-25 * 3600).timeIntervalSince1970]).compactMap { r in
                UsageSource(rawValue: r["source"]).map {
                    HourlyUsage(hour: Date(timeIntervalSince1970: Double(r["h"] as Int64)), source: $0,
                                tokens: .init(input: r["i"], cacheWrite5m: r["c5"], cacheWrite1h: r["c1"], cacheRead: r["r"], output: r["o"]), estimatedCost: r["cost"])
                }
            }
            s.billed = try Row.fetchAll(db, sql: "SELECT * FROM billed WHERE day >= ? ORDER BY day", arguments: [from]).compactMap { r in
                UsageSource(rawValue: r["source"]).map { BilledCost(source: $0, day: r["day"], item: r["item"], amount: r["amount"], currency: r["currency"]) }
            }
            // Only kinds present in the source's latest reading: a limit the provider stopped reporting is not current.
            s.limits = try Row.fetchAll(db, sql: """
                SELECT l.* FROM limits l JOIN (SELECT source, MAX(captured) m FROM limits GROUP BY source) x
                ON l.source = x.source AND l.captured = x.m
                """).compactMap(Self.limit)
            s.limitHistory = try Row.fetchAll(db, sql: "SELECT * FROM limits WHERE captured >= ? ORDER BY captured",
                                              arguments: [now.addingTimeInterval(-7 * 86400).timeIntervalSince1970]).compactMap(Self.limit)
            s.balances = try Row.fetchAll(db, sql: "SELECT * FROM balance ORDER BY source, currency").compactMap { r in
                let currency: String = r["currency"]
                return UsageSource(rawValue: r["source"]).map { Balance(source: $0, amount: r["amount"], currency: currency.isEmpty ? nil : currency, capturedAt: Date(timeIntervalSince1970: r["captured"])) }
            }
            for source in [UsageSource.claudeCode] {
                if let r = try Row.fetchOne(db, sql: "SELECT * FROM usage WHERE source = ? AND sidechain = 0 ORDER BY ts DESC LIMIT 1", arguments: [source.rawValue]) {
                    let u = Self.record(r), t = u.tokens
                    s.contexts.append(.init(source: source, model: u.model, tokens: t.input + t.cacheWrite + t.cacheRead, timestamp: u.timestamp))
                }
            }
            return s
        }
    }

    private static let deviceSources = UsageSource.allCases.filter { $0.scope == .device }.map { "'\($0.rawValue)'" }.joined(separator: ",")

    private static func record(_ r: Row) -> UsageRecord {
        UsageRecord(source: UsageSource(rawValue: r["source"]) ?? .claudeCode, key: r["key"], timestamp: Date(timeIntervalSince1970: r["ts"]), day: r["day"],
                    model: r["model"], tokens: .init(input: r["input"], cacheWrite5m: r["cw5"], cacheWrite1h: r["cw1"], cacheRead: r["cr"], output: r["output"]),
                    webSearches: r["searches"], speed: r["speed"], geo: r["geo"], estimatedCost: r["cost"], isSidechain: r["sidechain"], requests: r["requests"])
    }

    private static func limit(_ r: Row) -> LimitReading? {
        guard let source = UsageSource(rawValue: r["source"]) else { return nil }
        let resets: Double? = r["resets"], used: Int? = r["used"], total: Int? = r["total"]
        return LimitReading(source: source, kind: r["kind"], window: .init(type: r["type"], name: r["name"]), percent: r["percent"],
                            resetsAt: resets.map(Date.init(timeIntervalSince1970:)), capturedAt: Date(timeIntervalSince1970: r["captured"]),
                            amount: used.flatMap { u in total.map { .init(used: u, total: $0) } })
    }
}

extension LimitReading.Window {
    var stored: (String, String?) {
        switch self { case .session: ("session", nil); case .weekly: ("weekly", nil); case .weeklyScoped(let s): ("scoped", s); case .other(let n): ("other", n) }
    }
    init(type: String, name: String?) {
        switch type { case "session": self = .session; case "weekly": self = .weekly; case "scoped": self = .weeklyScoped(name); default: self = .other(name ?? type) }
    }
}
