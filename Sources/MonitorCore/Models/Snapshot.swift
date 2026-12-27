import Foundation

public struct DailyUsage: Equatable, Sendable {
    public var day: String
    public var source: UsageSource
    public var model: String
    public var tokens: TokenCounts
    public var requests: Int
    /// Stored rows behind this figure. Tells "no data" apart from "zero requests reported".
    public var records: Int
    /// Sum of the estimates that exist. See `unpricedRecords` for what is missing from it.
    public var estimatedCost: Double
    public var unpricedRecords: Int

    public init(day: String, source: UsageSource, model: String, tokens: TokenCounts, requests: Int,
                estimatedCost: Double, unpricedRecords: Int, records: Int? = nil) {
        self.records = records ?? requests
        self.day = day; self.source = source; self.model = model; self.tokens = tokens
        self.requests = requests; self.estimatedCost = estimatedCost; self.unpricedRecords = unpricedRecords
    }
}

public struct HourlyUsage: Equatable, Sendable {
    public var hour: Date
    public var source: UsageSource
    public var tokens: TokenCounts
    public var estimatedCost: Double
    public init(hour: Date, source: UsageSource, tokens: TokenCounts, estimatedCost: Double) {
        self.hour = hour; self.source = source; self.tokens = tokens; self.estimatedCost = estimatedCost
    }
}

/// Tokens in the prompt of the most recent main-thread response. The window size is not in the
/// transcripts, so no percentage is derived.
public struct ContextReading: Equatable, Sendable {
    public var source: UsageSource
    public var model: String
    public var tokens: Int
    public var timestamp: Date
    public init(source: UsageSource, model: String, tokens: Int, timestamp: Date) {
        self.source = source; self.model = model; self.tokens = tokens; self.timestamp = timestamp
    }
}

public enum Period: String, CaseIterable, Sendable, Identifiable {
    case day, week, month, quarter
    public var id: String { rawValue }
    public var days: Int { switch self { case .day: 1; case .week: 7; case .month: 30; case .quarter: 90 } }
}

/// Everything the interface shows, read from the local database in one pass.
public struct DashboardSnapshot: Equatable, Sendable {
    public var generatedAt: Date
    public var statuses: [UsageSource: SourceStatus]
    public var limits: [LimitReading]
    public var limitHistory: [LimitReading]
    public var daily: [DailyUsage]
    public var hourly: [HourlyUsage]
    public var billed: [BilledCost]
    public var contexts: [ContextReading]
    public var balances: [Balance] = []

    public init(generatedAt: Date = .now, statuses: [UsageSource: SourceStatus] = [:], limits: [LimitReading] = [],
                limitHistory: [LimitReading] = [], daily: [DailyUsage] = [], hourly: [HourlyUsage] = [],
                billed: [BilledCost] = [], contexts: [ContextReading] = []) {
        self.generatedAt = generatedAt; self.statuses = statuses; self.limits = limits
        self.limitHistory = limitHistory; self.daily = daily; self.hourly = hourly
        self.billed = billed; self.contexts = contexts
    }

    public struct Totals: Equatable, Sendable {
        public var tokens = TokenCounts()
        public var requests = 0
        public var records = 0
        public var estimatedCost = 0.0
        public var unpricedRecords = 0
        /// Nil when nothing in the selection has a known price.
        public var estimate: Double? { unpricedRecords == records ? nil : estimatedCost }
    }

    public func rows(_ sources: Set<UsageSource>, days: Set<String>) -> [DailyUsage] {
        daily.filter { sources.contains($0.source) && days.contains($0.day) }
    }

    public func totals(_ sources: Set<UsageSource>, days: [String]) -> Totals {
        rows(sources, days: Set(days)).reduce(into: Totals()) {
            $0.tokens = $0.tokens + $1.tokens
            $0.requests += $1.requests
            $0.records += $1.records
            $0.estimatedCost += $1.estimatedCost
            $0.unpricedRecords += $1.unpricedRecords
        }
    }

    /// Billed amounts by currency. Different currencies are never added.
    public func billedTotals(from day: String, source: UsageSource? = nil) -> [String: Double] {
        billed.filter { $0.day >= day && (source == nil || $0.source == source) }
            .reduce(into: [:]) { $0[$1.currency, default: 0] += $1.amount }
    }

    /// The latest Claude Code response on this Mac: which model gave it, and whether it is recent enough to call it in use.
    public func latestModel(now: Date) -> (id: String, at: Date, inUse: Bool)? {
        contexts.filter { $0.source == .claudeCode }.max { $0.timestamp < $1.timestamp }
            .map { ($0.model, $0.timestamp, now.timeIntervalSince($0.timestamp) < 600) }
    }

    /// The limit that will stop the user first: session or week, whichever has less left.
    /// Limits for a single model are left out, because the other models keep working.
    public var tightestLimit: LimitReading? { tightestLimit(of: .claude) }

    /// Services without a session or week, such as ElevenLabs, use whatever limit they have.
    public func tightestLimit(of provider: Provider) -> LimitReading? {
        let all = currentLimits(of: provider), main = all.filter { $0.window == .session || $0.window == .weekly }
        return (main.isEmpty ? all : main).max { $0.percent < $1.percent }
    }

    /// What the menu bar shows: the week, or the only limit there is for services without one.
    public func menuBarLimit(of provider: Provider) -> LimitReading? {
        currentLimits(of: provider).first { $0.window == .weekly } ?? tightestLimit(of: provider)
    }

    /// Whether anything besides the time of reading differs, so an identical reading does not redraw the interface.
    public func hasSameContent(as other: DashboardSnapshot) -> Bool {
        var o = other
        o.generatedAt = generatedAt
        return self == o
    }

    public func balances(of provider: Provider) -> [Balance] { balances.filter { $0.source == provider.limitSource } }

    public func currentLimits(of provider: Provider) -> [LimitReading] { currentLimits.filter { $0.source == provider.limitSource } }

    public var currentLimits: [LimitReading] { limits.filter { !$0.isExpired(at: generatedAt) } }

    public func status(_ source: UsageSource) -> SourceStatus { statuses[source] ?? .init(state: .notConfigured) }
}
