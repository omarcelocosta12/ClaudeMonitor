import Foundation
import Testing
@testable import MonitorCore

@Suite struct AlertTests {
    func limit(_ p: Double, resets: TimeInterval? = 3600) -> LimitReading {
        .init(source: .claudePlan, kind: "session", window: .session, percent: p, resetsAt: resets.map { testNow + $0 }, capturedAt: testNow)
    }
    func run(_ l: LimitReading, _ sent: Set<String> = []) -> [LimitAlert] { LimitAlerts.evaluate([l], warn: 80, critical: 95, sent: sent, now: testNow) }

    @Test func firesOncePerLevelAndWindow() throws {
        #expect(run(limit(79.9)).isEmpty)
        let warning = try #require(run(limit(80)).first)
        #expect(warning.level == .warning)
        #expect(run(limit(90, resets: 3605), [warning.key]).isEmpty)
        let critical = try #require(run(limit(96), [warning.key]).first)
        #expect(critical.level == .critical)
        #expect(run(limit(85), [critical.key]).isEmpty)
        #expect(run(limit(85, resets: 6 * 3600), [warning.key, critical.key]).count == 1)
    }
    @Test func whatIsLeftComplementsWhatIsUsed() {
        for (used, left) in [(0.0, 100.0), (7, 93), (7.5, 92), (99.6, 0), (112, 0)] { #expect(limit(used).remainingPercent == left) }
    }
    @Test func theTightestLimitDecidesWhatIsLeft() {
        func l(_ w: LimitReading.Window, _ p: Double, resets: TimeInterval = 3600) -> LimitReading {
            .init(source: .claudePlan, kind: "\(w)", window: w, percent: p, resetsAt: testNow + resets, capturedAt: testNow)
        }
        func left(_ limits: [LimitReading]) -> Double? { DashboardSnapshot(generatedAt: testNow, limits: limits).tightestLimit?.remainingPercent }
        #expect(left([l(.session, 8), l(.weekly, 82), l(.weeklyScoped("Fable"), 86)]) == 18)
        #expect(left([l(.session, 90), l(.weekly, 82)]) == 10)
        #expect(left([l(.session, 8), l(.weekly, 82, resets: -1)]) == 92)
        #expect(left([]) == nil)
    }
    @Test func theLatestResponseNamesTheModelInUse() {
        func s(_ readings: [(String, TimeInterval)]) -> DashboardSnapshot {
            .init(generatedAt: testNow, contexts: readings.map { .init(source: .claudeCode, model: $0.0, tokens: 1, timestamp: testNow - $0.1) })
        }
        let current = s([("claude-haiku-5-5", 900), ("claude-opus-5-6", 30)]).latestModel(now: testNow)
        #expect(current?.id == "claude-opus-5-6")
        #expect(current?.inUse == true)
        #expect(s([("claude-opus-5-6", 3600)]).latestModel(now: testNow)?.inUse == false)
        #expect(s([]).latestModel(now: testNow) == nil)
    }
    @Test func newTokensLeaveCacheReadsOut() {
        let t = TokenCounts(input: 404, cacheWrite5m: 200, cacheWrite1h: 1_000, cacheRead: 47_303_343, output: 300)
        #expect(t.new == 1_904)
        #expect(t.total == t.new + 47_303_343)
    }
    @Test func ignoresExpiredWindows() { #expect(run(limit(99, resets: -1)).isEmpty) }
}
