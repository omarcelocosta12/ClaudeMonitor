import Foundation
import MonitorCore

/// Invented values for layout review only.
enum Fixtures {
    static let now = Date.now
    static func limit(_ s: UsageSource, _ w: LimitReading.Window, _ p: Double, hours: Double, ago: Double = 60) -> LimitReading {
        .init(source: s, kind: "\(w)", window: w, percent: p, resetsAt: now.addingTimeInterval(hours * 3600), capturedAt: now.addingTimeInterval(-ago))
    }
    static func wave(_ i: Int) -> Double { 0.55 + 0.4 * sin(Double(i) * 1.7) + (i % 7 < 2 ? -0.1 : 0.12) }

    static var usage: [DailyUsage] {
        Days.last(90, endingAt: now).enumerated().flatMap { i, d -> [DailyUsage] in
            let k = max(0.03, wave(i))
            func t(_ s: Double) -> TokenCounts { .init(input: Int(90_000 * s), cacheWrite5m: 0, cacheWrite1h: Int(2_400_000 * s), cacheRead: Int(61_000_000 * s), output: Int(410_000 * s)) }
            return [.init(day: d, source: .claudeCode, model: "claude-opus-5-6", tokens: t(k), requests: Int(420 * k), estimatedCost: 41 * k, unpricedRecords: 0),
                    .init(day: d, source: .claudeCode, model: "claude-fable-5-2", tokens: t(k * 0.24), requests: Int(88 * k), estimatedCost: 19 * k, unpricedRecords: 0),
                    .init(day: d, source: .claudeCode, model: "claude-haiku-5-5", tokens: t(k * 0.03), requests: Int(30 * k), estimatedCost: 0.2 * k, unpricedRecords: 0)]
        }
    }
    static var hourly: [HourlyUsage] {
        let h0 = Calendar.current.dateInterval(of: .hour, for: now)!.start
        return (0..<24).map { .init(hour: h0.addingTimeInterval(Double(-$0) * 3600), source: .claudeCode, tokens: .init(cacheRead: Int(5_000_000 * max(0, wave($0)))), estimatedCost: 3 * max(0, wave($0))) }
    }
    static let ok = SourceStatus(state: .connected, lastSuccess: now.addingTimeInterval(-90))
    static var history: [LimitReading] {
        (0..<240).flatMap { i -> [LimitReading] in
            let at = now.addingTimeInterval(Double(i - 239) * 2520)
            return [.init(source: .claudePlan, kind: "session", window: .session, percent: Double(i % 7) * 11 + 4, resetsAt: nil, capturedAt: at),
                    .init(source: .claudePlan, kind: "weekly_all", window: .weekly, percent: Double(i) * 0.26, resetsAt: nil, capturedAt: at)]
        }
    }

    static var full: DashboardSnapshot {
        .init(generatedAt: now,
              statuses: [.claudeCode: ok, .claudePlan: ok, .claudeAdmin: ok],
              limits: [limit(.claudePlan, .session, 42, hours: 2.2), limit(.claudePlan, .weekly, 63, hours: 76), limit(.claudePlan, .weeklyScoped("Fable"), 28, hours: 76)],
              limitHistory: history, daily: usage, hourly: hourly,
              billed: Days.last(30, endingAt: now).enumerated().map { .init(source: .claudeAdmin, day: $1, item: "Claude Opus 5.6 · Output", amount: 2.4 * max(0.05, wave($0)), currency: "USD") },
              contexts: [.init(source: .claudeCode, model: "claude-opus-5-6", tokens: 182_400, timestamp: now)])
    }
    static var critical: DashboardSnapshot {
        var s = full
        s.limits = [limit(.claudePlan, .session, 97, hours: 0.6, ago: 1500), limit(.claudePlan, .weekly, 84, hours: 30, ago: 1500)]
        s.statuses[.claudePlan] = .init(state: .failed("Claude Code did not respond in time."), lastSuccess: now.addingTimeInterval(-1500))
        s.contexts[0].tokens = 912_000
        return s
    }
    /// Both alert levels reached, with a healthy reading. Used on the website.
    static var nearLimit: DashboardSnapshot {
        var s = services
        s.limits.removeAll { $0.source == .claudePlan }
        s.limits += [limit(.claudePlan, .session, 97, hours: 0.6), limit(.claudePlan, .weekly, 84, hours: 30)]
        return s
    }
    /// What most people see: a subscription and no admin key.
    static var subscription: DashboardSnapshot { var s = full; s.billed = []; s.statuses[.claudeAdmin] = nil; return s }
    /// Every service connected.
    static var services: DashboardSnapshot {
        var s = subscription
        for x in [UsageSource.chatGPT, .gemini, .elevenLabs] { s.statuses[x] = ok }
        s.limits += [limit(.chatGPT, .session, 18, hours: 3.4), limit(.chatGPT, .weekly, 47, hours: 101),
                     limit(.gemini, .session, 32, hours: 2.6), limit(.gemini, .weekly, 8, hours: 160),
                     limit(.gemini, .other("Claude and GPT models · Session"), 86, hours: 1.9), limit(.gemini, .other("Claude and GPT models · Week"), 50, hours: 158)]
        var credits = limit(.elevenLabs, .other("Credits"), 39.4, hours: 290)
        credits.amount = .init(used: 39_412, total: 100_000)
        s.limits.append(credits)
        return s
    }
    /// Every service there is.
    static var everything: DashboardSnapshot {
        var s = services
        for x in [UsageSource.openRouter, .deepSeek, .kimi, .deepL, .runway] { s.statuses[x] = ok }
        s.balances = [.init(source: .openRouter, amount: 74.75, currency: "USD", capturedAt: now - 60), .init(source: .deepSeek, amount: 110, currency: "CNY", capturedAt: now - 60),
                      .init(source: .deepSeek, amount: 8.2, currency: "USD", capturedAt: now - 60), .init(source: .kimi, amount: 49.59, currency: "USD", capturedAt: now - 60),
                      .init(source: .runway, amount: 1250, currency: nil, capturedAt: now - 60)]
        var c = limit(.deepL, .other("Characters"), 36, hours: 400)
        c.amount = .init(used: 180_118, total: 500_000)
        s.limits.append(c)
        return s
    }
    static var refusedElevenLabs: DashboardSnapshot {
        var s = services
        s.limits.removeAll { $0.source == .elevenLabs }; s.billed.removeAll { $0.source == .elevenLabs }
        s.statuses[.elevenLabs] = .init(state: .failed("The key works, but it needs read access to User. Turn it on in ElevenLabs."))
        return s
    }
    /// A new build that macOS does not let read the saved keys yet.
    static func locked(_ source: UsageSource, empty: Bool = false) -> DashboardSnapshot {
        var s = source == .openAIAdmin ? paidAPI : everything
        s.statuses[source] = .init(state: .failed("macOS needs your permission to use this key."))
        if empty { s.limits.removeAll { $0.source == source }; s.balances.removeAll { $0.source == source }; s.billed.removeAll { $0.source == source } }
        return s
    }
    static func geminiAPI(only: Bool = false, failed: Bool = false) -> DashboardSnapshot {
        var s = services
        if only { s.limits.removeAll { $0.source == .gemini }; s.statuses[.gemini] = nil }
        s.statuses[.geminiAPI] = failed ? .init(state: .failed("The key works, but it needs the Monitoring Viewer role in this project.")) : ok
        guard !failed else { return s }
        for (project, model, used, total) in [("shop-app", "gemini-3-pro", 212, 250), ("shop-app", "gemini-3-flash", 340, 1500), ("portfolio", "gemini-3-flash", 96, 1500)] where !only || project == "shop-app" {
            var l = limit(.geminiAPI, .other(only ? model : "\(model) · \(project)"), Double(used) / Double(total) * 100, hours: 9.5)
            l.kind = "\(project)|\(model)"; l.amount = .init(used: used, total: total)
            s.limits.append(l)
        }
        return s
    }
    static var staleBalance: DashboardSnapshot { var s = everything; s.statuses[.openRouter] = .init(state: .failed("Key rejected")); return s }
    static var noBalance: DashboardSnapshot { var s = staleBalance; s.balances.removeAll { $0.source == .openRouter }; return s }
    /// Plans plus the paid APIs.
    static var paidAPI: DashboardSnapshot {
        var s = services
        s.billed = full.billed
        s.statuses[.openAIAdmin] = ok
        s.billed.append(.init(source: .elevenLabs, day: Days.key(now), item: "Beyond the plan", amount: 4.2, currency: "USD"))
        for d in Days.last(20, endingAt: now, in: Days.utc) {
            s.billed.append(.init(source: .openAIAdmin, day: d, item: "Text models", amount: 0.87, currency: "USD"))
            s.daily.append(.init(day: d, source: .openAIAdmin, model: "gpt", tokens: .init(input: 210_000, output: 48_000), requests: 60, estimatedCost: 0, unpricedRecords: 60))
        }
        return s
    }
    /// A key and no plan, and a key that was refused.
    static var onlyAPI: DashboardSnapshot { var s = paidAPI; s.statuses[.chatGPT] = nil; s.limits.removeAll { $0.source == .chatGPT }; return s }
    static var refusedKey: DashboardSnapshot { var s = services; s.statuses[.openAIAdmin] = .init(state: .failed("This is not an admin key")); return s }
    static var firstUse: DashboardSnapshot {
        var s = full
        s.limits = []; s.limitHistory = []; s.billed = []
        s.daily = s.daily.filter { $0.source == .claudeCode }
        s.statuses = [.claudeCode: ok]
        s.contexts[0].timestamp = now.addingTimeInterval(-3 * 3600)
        return s
    }
}
