import Foundation

/// Whether a source describes activity recorded on this Mac or an organization's API account.
/// The two can overlap (Claude Code running on an API key), so totals never add them together.
public enum UsageScope: String, Codable, Sendable {
    case device
    case api
}

/// Every place a number can come from. Shown to the user next to the number.
public enum UsageSource: String, CaseIterable, Codable, Sendable {
    case claudeCode = "claude.code"
    case claudePlan = "claude.plan"
    case claudeAdmin = "claude.admin"
    case chatGPT = "openai.codex"
    case openAIAdmin = "openai.admin"
    case gemini = "google.antigravity"
    case geminiAPI = "google.gemini-api"
    case elevenLabs = "elevenlabs.credits"
    case openRouter = "openrouter.credits"
    case deepSeek = "deepseek.balance"
    case kimi = "moonshot.balance"
    case deepL = "deepl.usage"
    case runway = "runway.credits"

    public var scope: UsageScope {
        switch self {
        case .claudeCode, .claudePlan: .device
        case .claudeAdmin, .openAIAdmin, .chatGPT, .gemini, .geminiAPI, .elevenLabs, .openRouter, .deepSeek, .kimi, .deepL, .runway: .api
        }
    }
}

/// A service with its own tab.
public enum Provider: String, CaseIterable, Codable, Sendable, Identifiable {
    case claude, chatGPT, gemini, elevenLabs, openRouter, deepSeek, kimi, deepL, runway
    public var id: String { rawValue }

    public static let menuBarMaximum = 3
    /// The services in the menu bar, in tab order. Before the user chooses, the first two connected.
    public static func inMenuBar(chosen: [Provider]?, connected: [Provider]) -> [Provider] {
        guard let chosen else { return Array(connected.prefix(2)) }
        return Array(connected.filter(chosen.contains).prefix(menuBarMaximum))
    }
    /// Where the service's limits come from.
    public var limitSource: UsageSource {
        switch self { case .claude: .claudePlan; case .chatGPT: .chatGPT; case .gemini: .gemini; case .elevenLabs: .elevenLabs
        case .openRouter: .openRouter; case .deepSeek: .deepSeek; case .kimi: .kimi; case .deepL: .deepL; case .runway: .runway }
    }
    /// Limits of the paid API that sit beside the plan's and never mix with them.
    public var apiLimitSource: UsageSource? { self == .gemini ? .geminiAPI : nil }
    /// The API key that connects the service. Nil for services that a tool on this Mac reads.
    public var key: Secret? {
        switch self {
        case .claude, .chatGPT, .gemini: nil
        case .elevenLabs: .elevenLabsKey
        case .openRouter: .openRouterKey
        case .deepSeek: .deepSeekKey
        case .kimi: .kimiKey
        case .deepL: .deepLKey
        case .runway: .runwayKey
        }
    }
    /// Prepaid services report what is left and no total, so they have an amount and never a percentage.
    public var isPrepaid: Bool { switch self { case .openRouter, .deepSeek, .kimi, .runway: true; default: false } }
    /// Where the bill of the paid API comes from. Nil when the service has no official report an app can read.
    public var billSource: UsageSource? {
        switch self { case .claude: .claudeAdmin; case .chatGPT: .openAIAdmin; case .elevenLabs: .elevenLabs; default: nil }
    }
}

/// Normalized token counts. The five fields never overlap, so `total` is a plain sum.
public struct TokenCounts: Equatable, Sendable, Codable {
    public var input: Int
    public var cacheWrite5m: Int
    public var cacheWrite1h: Int
    public var cacheRead: Int
    public var output: Int

    public init(input: Int = 0, cacheWrite5m: Int = 0, cacheWrite1h: Int = 0, cacheRead: Int = 0, output: Int = 0) {
        self.input = input
        self.cacheWrite5m = cacheWrite5m
        self.cacheWrite1h = cacheWrite1h
        self.cacheRead = cacheRead
        self.output = output
    }

    public var cacheWrite: Int { cacheWrite5m + cacheWrite1h }
    public var total: Int { input + cacheWrite + cacheRead + output }
    /// Tokens processed for the first time. Every response reads the whole conversation again from the cache, so
    /// `total` grows to many times the work done; views lead with this figure and name cache reads apart.
    public var new: Int { input + cacheWrite + output }

    public static func + (a: Self, b: Self) -> Self {
        .init(input: a.input + b.input, cacheWrite5m: a.cacheWrite5m + b.cacheWrite5m,
              cacheWrite1h: a.cacheWrite1h + b.cacheWrite1h, cacheRead: a.cacheRead + b.cacheRead,
              output: a.output + b.output)
    }
}

/// One response (local sources) or one time bucket (API sources).
public struct UsageRecord: Equatable, Sendable {
    public var source: UsageSource
    /// Stable identity within the source. Writing the same key twice replaces, never adds.
    public var key: String
    public var timestamp: Date
    /// Calendar day the record belongs to: local for events, UTC for API buckets.
    public var day: String
    public var model: String
    public var tokens: TokenCounts
    public var webSearches: Int
    public var speed: String?
    public var geo: String?
    /// List-price estimate in USD. Nil when the model has no known price.
    public var estimatedCost: Double?
    public var isSidechain: Bool
    /// Responses covered by this record. Zero when the provider does not report it.
    public var requests: Int

    public init(source: UsageSource, key: String, timestamp: Date, day: String, model: String, tokens: TokenCounts,
                webSearches: Int = 0, speed: String? = nil, geo: String? = nil, estimatedCost: Double? = nil,
                isSidechain: Bool = false, requests: Int = 1) {
        self.source = source; self.key = key; self.timestamp = timestamp; self.day = day; self.model = model
        self.tokens = tokens; self.webSearches = webSearches; self.speed = speed; self.geo = geo
        self.estimatedCost = estimatedCost; self.isSidechain = isSidechain
        self.requests = requests
    }
}

/// An amount the provider says it billed. Never derived from tokens.
public struct BilledCost: Equatable, Sendable {
    public var source: UsageSource
    public var day: String
    public var item: String
    public var amount: Double
    public var currency: String

    public init(source: UsageSource, day: String, item: String, amount: Double, currency: String) {
        self.source = source; self.day = day; self.item = item; self.amount = amount; self.currency = currency
    }
}

/// What is left of a prepaid balance.
public struct Balance: Equatable, Sendable {
    public var source: UsageSource
    public var amount: Double
    /// Nil when the service counts in credits of its own.
    public var currency: String?
    public var capturedAt: Date
    public init(source: UsageSource, amount: Double, currency: String?, capturedAt: Date) {
        self.source = source; self.amount = amount; self.currency = currency; self.capturedAt = capturedAt
    }
}

/// A limit window as reported by the provider.
public struct LimitReading: Equatable, Sendable, Identifiable {
    public enum Window: Equatable, Sendable {
        case session
        case weekly
        case weeklyScoped(String?)
        case other(String)
    }

    public var source: UsageSource
    public var kind: String
    public var window: Window
    /// Share used, 0–100. Providers can report values above 100.
    public var percent: Double
    public var resetsAt: Date?
    public var capturedAt: Date
    /// Set when the provider reports an amount and not only a share.
    public var amount: Amount?

    public struct Amount: Equatable, Sendable {
        public var used: Int, total: Int
        public init(used: Int, total: Int) { self.used = used; self.total = total }
    }

    public init(source: UsageSource, kind: String, window: Window, percent: Double, resetsAt: Date?, capturedAt: Date, amount: Amount? = nil) {
        self.amount = amount
        self.source = source; self.kind = kind; self.window = window; self.percent = percent
        self.resetsAt = resetsAt; self.capturedAt = capturedAt
    }

    public var id: String { "\(source.rawValue):\(kind)" }

    /// Whole points left. Complements the rounded share used, so the two always add up to 100.
    public var remainingPercent: Double { max(0, 100 - percent.rounded()) }

    /// Where the week is heading if use goes on as it has since the week began. Nil too early to tell, or once it is used up.
    public enum Pace: Equatable, Sendable { case lasts, runsOut(Date) }
    public func pace(at now: Date) -> Pace? {
        let week = 7 * 86400.0
        guard window == .weekly, percent > 0, percent < 100, let resetsAt, !isExpired(at: now) else { return nil }
        let start = resetsAt.addingTimeInterval(-week), elapsed = capturedAt.timeIntervalSince(start)
        guard elapsed >= week * 0.05, elapsed <= week else { return nil }
        let end = start.addingTimeInterval(elapsed * 100 / percent)
        return end >= resetsAt ? .lasts : .runsOut(max(end, now))
    }

    /// After the reset time the old percentage no longer describes anything.
    public func isExpired(at now: Date) -> Bool { resetsAt.map { $0 <= now } ?? false }
}

public enum ConnectionState: Equatable, Sendable {
    /// The user has not turned this source on.
    case notConfigured
    /// Configured or automatic, but there is nothing on this Mac to read.
    case noData(String)
    case connected
    case failed(String)

    /// The service refused the key, so trying again changes nothing. Every such message names the key.
    public var isKeyProblem: Bool {
        guard case .failed(let why) = self else { return false }
        return why.localizedCaseInsensitiveContains("key")
    }
    static let keyAccessMessage = "macOS needs your permission to use this key."
    /// The key is saved, but this build may not read it yet. A button can ask.
    public var needsKeyAccess: Bool { self == .failed(Self.keyAccessMessage) }
}

public struct SourceStatus: Equatable, Sendable {
    public var state: ConnectionState
    public var lastSuccess: Date?
    public init(state: ConnectionState, lastSuccess: Date? = nil) {
        self.state = state; self.lastSuccess = lastSuccess
    }
}

/// What a provider adapter produces in one refresh.
public struct ProviderBatch: Sendable {
    public var records: [UsageRecord] = []
    public var billed: [BilledCost] = []
    public var limits: [LimitReading] = []
    public init(records: [UsageRecord] = [], billed: [BilledCost] = [], limits: [LimitReading] = []) {
        self.records = records; self.billed = billed; self.limits = limits
    }
}
