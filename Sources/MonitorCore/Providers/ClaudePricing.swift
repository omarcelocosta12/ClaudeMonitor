import Foundation

/// Anthropic list prices in USD per million tokens.
/// Source: https://platform.claude.com/docs/en/about-claude/pricing, read on 2026-12-26.
/// Change `version` whenever a number changes: stored estimates are then recomputed.
public enum ClaudePricing {
    public static let version = "2026-12-26"

    struct Rate {
        var input: Double, output: Double, cacheRead: Double
        var hasFast = false
        var hasResidency = true
        var write5m: Double { input * 1.25 }
        var write1h: Double { input * 2 }
    }

    private static let rates: [String: Rate] = {
        var r: [String: Rate] = [:]
        func set(_ ids: [String], _ i: Double, _ o: Double, _ c: Double, fast: Bool = false, residency: Bool = true) {
            for id in ids { r["claude-" + id] = Rate(input: i, output: o, cacheRead: c, hasFast: fast, hasResidency: residency) }
        }
        set(["fable-5-2", "mythos-5-2"], 8, 40, 0.20, fast: true)
        set(["fable-5-1", "mythos-5-1"], 10, 50, 0.25)
        set(["fable-5", "mythos-5"], 10, 50, 1)
        set(["opus-5-6", "opus-5-5"], 4, 20, 0.20, fast: true)
        set(["opus-5"], 5, 25, 0.50, fast: true)
        set(["opus-4-8", "opus-4-7", "opus-4-6"], 5, 25, 0.50)
        set(["opus-4-5"], 5, 25, 0.50, residency: false)
        set(["opus-4-1", "opus-4", "opus-4-0"], 15, 75, 1.50, residency: false)
        set(["sonnet-5-6", "sonnet-5-5"], 2, 10, 0.10)
        set(["sonnet-5"], 2, 10, 0.20)
        set(["sonnet-4-6"], 3, 15, 0.30)
        set(["sonnet-4-5", "sonnet-4", "sonnet-4-0"], 3, 15, 0.30, residency: false)
        set(["haiku-4-5"], 1, 5, 0.10, residency: false)
        return r
    }()
    private static let webSearch = 0.01

    static func rate(model: String, promptTokens: Int) -> Rate? {
        var id = model.replacingOccurrences(of: "[1m]", with: "")
        if let dated = id.range(of: "-[0-9]{8}$", options: .regularExpression) { id.removeSubrange(dated) }
        if id == "claude-haiku-5-5" {
            return promptTokens > 100_000 ? Rate(input: 0.50, output: 2.50, cacheRead: 0.05) : Rate(input: 0.10, output: 0.50, cacheRead: 0.01)
        }
        return rates[id]
    }

    /// Estimate for one response. Nil when the model or the speed has no published price.
    public static func estimate(_ r: UsageRecord) -> Double? {
        let t = r.tokens
        guard let p = rate(model: r.model, promptTokens: t.input + t.cacheWrite + t.cacheRead) else { return nil }
        var tokens = Double(t.input) * p.input + Double(t.cacheWrite5m) * p.write5m + Double(t.cacheWrite1h) * p.write1h
            + Double(t.cacheRead) * p.cacheRead + Double(t.output) * p.output
        if r.speed == "fast" {
            guard p.hasFast else { return nil }
            tokens *= 2
        }
        if r.geo == "us", p.hasResidency { tokens *= 1.1 }
        return tokens / 1_000_000 + Double(r.webSearches) * webSearch
    }
}
