import Foundation
import Testing
@testable import MonitorCore

@Suite struct ClaudeCodeTests {
    @Test func countsRepeatedLinesOnceAcrossFiles() async throws {
        let dir = try TempDir(), store = try MonitorStore(inMemory: ())
        try dir.write("a/one.jsonl", claudeLine() + claudeLine() + claudeLine(id: "msg_2", request: "req_2"))
        try dir.write("a/fork.jsonl", claudeLine())
        try dir.write("a/s/subagents/agent.jsonl", claudeLine(id: "msg_3", request: "req_3"))
        #expect(try await ClaudeCodeAdapter(roots: [dir.url]).collect(into: store, configuration: config, now: testNow) == .connected)
        let t = try store.snapshot(now: testNow, statuses: [:]).totals([.claudeCode], days: ["2026-12-20"])
        #expect(t.requests == 3)
        #expect(t.tokens == TokenCounts(input: 30, cacheWrite1h: 3000, cacheRead: 15000, output: 600))
    }

    @Test func readsOnlyWhatWasAppendedAndWaitsForTheEndOfALine() async throws {
        let dir = try TempDir(), store = try MonitorStore(inMemory: ()), adapter = ClaudeCodeAdapter(roots: [dir.url])
        let second = claudeLine(id: "msg_2", request: "req_2"), half = second.index(second.startIndex, offsetBy: 120)
        try dir.write("a.jsonl", claudeLine() + second[..<half])
        _ = try await adapter.collect(into: store, configuration: config, now: testNow)
        #expect(try store.recordCount(.claudeCode) == 1)
        try dir.append("a.jsonl", String(second[half...]))
        _ = try await adapter.collect(into: store, configuration: config, now: testNow)
        #expect(try store.recordCount(.claudeCode) == 2)
    }

    @Test func rereadsATruncatedFileWithoutDoubleCounting() async throws {
        let dir = try TempDir(), store = try MonitorStore(inMemory: ()), adapter = ClaudeCodeAdapter(roots: [dir.url])
        let f = try dir.write("a.jsonl", claudeLine() + claudeLine(id: "msg_2"))
        _ = try await adapter.collect(into: store, configuration: config, now: testNow)
        try FileManager.default.removeItem(at: f)
        try dir.write("a.jsonl", claudeLine())
        _ = try await adapter.collect(into: store, configuration: config, now: testNow)
        #expect(try store.recordCount(.claudeCode) == 2)
    }

    @Test func keepsTheLongestOutputOfAStreamedResponse() async throws {
        let dir = try TempDir(), store = try MonitorStore(inMemory: ())
        try dir.write("a.jsonl", claudeLine(output: 5) + claudeLine(output: 900) + claudeLine(output: 7))
        _ = try await ClaudeCodeAdapter(roots: [dir.url]).collect(into: store, configuration: config, now: testNow)
        #expect(try store.snapshot(now: testNow, statuses: [:]).daily.first?.tokens.output == 900)
    }

    @Test func handlesLinesLongerThanAChunk() throws {
        let dir = try TempDir()
        let f = try dir.write("a.jsonl", claudeLine(extra: #","pad":"\#(String(repeating: "x", count: 50_000))""#) + claudeLine(id: "b"))
        var n = 0
        let end = try LineReader.read(f, from: 0, containing: ["\"usage\""], chunk: 1024) { _ in n += 1 }
        #expect(n == 2)
        #expect(end == UInt64(try Data(contentsOf: f).count))
    }

    @Test func ignoresNoiseAndSyntheticResponses() {
        #expect(ClaudeCodeAdapter.record(from: Data("not json \"usage\"".utf8)) == nil)
        #expect(ClaudeCodeAdapter.record(from: Data(claudeLine(model: "<synthetic>").utf8)) == nil)
        #expect(ClaudeCodeAdapter.record(from: Data(#"{"type":"user","message":{"usage":{}}}"#.utf8)) == nil)
    }

    @Test func assignsTheLocalDay() throws {
        let line = Data(claudeLine(at: "2026-12-20T23:30:00.000Z").utf8)
        #expect(ClaudeCodeAdapter.record(from: line, zone: Days.utc)?.day == "2026-12-20")
        #expect(ClaudeCodeAdapter.record(from: line, zone: TimeZone(secondsFromGMT: 3600)!)?.day == "2026-12-21")
    }

    @Test func neverStoresMessageContent() async throws {
        let dir = try TempDir(), db = dir.url.appending(path: "m.sqlite")
        try dir.write("p/a.jsonl", claudeLine())
        let store = try MonitorStore(url: db)
        _ = try await ClaudeCodeAdapter(roots: [dir.url.appending(path: "p")]).collect(into: store, configuration: config, now: testNow)
        for suffix in ["", "-wal"] {
            let bytes = (try? Data(contentsOf: URL(filePath: db.path + suffix))) ?? Data()
            #expect(bytes.range(of: Data("secret prompt".utf8)) == nil)
        }
    }

    @Test func saysSoWhenThereIsNothingToRead() async throws {
        let dir = try TempDir()
        let s = try await ClaudeCodeAdapter(roots: [dir.url]).collect(into: MonitorStore(inMemory: ()), configuration: config, now: testNow)
        #expect(s == .noData("No Claude Code sessions"))
    }
}

@Suite struct PricingTests {
    func record(_ model: String, _ t: TokenCounts, speed: String? = nil, geo: String? = nil, searches: Int = 0) -> UsageRecord {
        .init(source: .claudeCode, key: "k", timestamp: testNow, day: "d", model: model, tokens: t, webSearches: searches, speed: speed, geo: geo)
    }
    let million = TokenCounts(input: 1_000_000, cacheWrite5m: 1_000_000, cacheWrite1h: 1_000_000, cacheRead: 1_000_000, output: 1_000_000)

    @Test func matchesThePublishedTable() throws {
        // input + 5m write + 1h write + read + output
        #expect(abs(try #require(ClaudePricing.estimate(record("claude-opus-5-6", million))) - 37.20) < 1e-9)
        #expect(abs(try #require(ClaudePricing.estimate(record("claude-fable-5-2", million))) - 74.20) < 1e-9)
        #expect(abs(try #require(ClaudePricing.estimate(record("claude-sonnet-4-5-20250929", million))) - 28.05) < 1e-9)
    }
    @Test func haikuDependsOnPromptLength() throws {
        #expect(abs(try #require(ClaudePricing.estimate(record("claude-haiku-5-5", .init(input: 100_000)))) - 0.01) < 1e-9)
        #expect(abs(try #require(ClaudePricing.estimate(record("claude-haiku-5-5", .init(input: 100_001)))) - 0.0500005) < 1e-9)
    }
    @Test func appliesModifiers() throws {
        let t = TokenCounts(input: 1_000_000)
        #expect(ClaudePricing.estimate(record("claude-opus-5-6", t, speed: "fast")) == 8)
        #expect(abs(try #require(ClaudePricing.estimate(record("claude-opus-5-6", t, geo: "us"))) - 4.4) < 1e-9)
        #expect(ClaudePricing.estimate(record("claude-opus-5-6", t, searches: 3)) == 4.03)
    }
    @Test func hasNoEstimateWithoutAPrice() {
        #expect(ClaudePricing.estimate(record("claude-unknown-9", million)) == nil)
        #expect(ClaudePricing.estimate(record("claude-sonnet-5-6", million, speed: "fast")) == nil)
    }
}

@Suite struct ClaudePlanTests {
    func report(_ limits: String) -> Data { Data((#"{"type":"system"}"# + "\n" + #"{"type":"assistant","usage_report":{"session":{},"rate_limits":\#(limits)}}"# + "\n").utf8) }

    @Test func readsDocumentedRows() {
        let out = report(#"{"limits":[{"kind":"session","percent":42.5,"resets_at":"2026-12-20T15:00:00Z","scope":null,"is_active":true},{"kind":"weekly_all","percent":63,"resets_at":null},{"kind":"weekly_scoped","percent":5,"resets_at":"2026-12-22T15:00:00Z","scope":{"model":{"display_name":"Fable"}}},{"kind":"new_kind","percent":1}]}"#)
        guard case .limits(let l) = ClaudePlanAdapter.parse(out, now: testNow) else { Issue.record("no limits"); return }
        #expect(l.map(\.window) == [.session, .weekly, .weeklyScoped("Fable"), .other("New Kind")])
        #expect(l.map(\.percent) == [42.5, 63, 5, 1])
        #expect(l[0].resetsAt == ISO8601.parse("2026-12-20T15:00:00Z"))
        #expect(Set(l.map(\.id)).count == 4)
    }
    @Test func tellsMissingLimitsFromAnOldVersion() {
        #expect(ClaudePlanAdapter.parse(report("null"), now: testNow) == .unavailable)
        #expect(ClaudePlanAdapter.parse(Data(#"{"type":"result","result":"text"}"#.utf8), now: testNow) == .unsupported)
        #expect(ClaudePlanAdapter.parse(Data(), now: testNow) == .unsupported)
    }
    @Test func staysOffUntilEnabled() async throws {
        let s = try await ClaudePlanAdapter(binaries: [URL(filePath: "/bin/false")]).collect(into: MonitorStore(inMemory: ()), configuration: .init(), now: testNow)
        #expect(s == .notConfigured)
    }
    @Test func runsABinaryWithoutInheritedCredentials() async throws {
        let dir = try TempDir(), store = try MonitorStore(inMemory: ())
        // Reports a limit only if no credential reached the child's environment.
        let f = try dir.write("claude", "#!/bin/sh\nenv | grep -qE 'ANTHROPIC|CLAUDE' && exit 1\necho '{\"usage_report\":{\"rate_limits\":{\"limits\":[{\"kind\":\"session\",\"percent\":7}]}}}'\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        #expect(try await ClaudePlanAdapter(binaries: [f]).collect(into: store, configuration: config, now: testNow) == .connected)
        #expect(try store.snapshot(now: testNow, statuses: [:]).currentLimits.first?.percent == 7)
    }
    @Test func killsAProgramThatHangs() async throws {
        await #expect(throws: Subprocess.TimedOut.self) {
            _ = try await Subprocess.run(URL(filePath: "/bin/sleep"), ["20"], environment: [:], directory: URL(filePath: "/tmp"), timeout: 0.2)
        }
    }
}

@Suite struct StoreTests {
    @Test func showsOnlyLimitsFromTheLatestReadingAndDropsExpiredOnes() throws {
        let store = try MonitorStore(inMemory: ())
        func l(_ k: String, _ p: Double, at: TimeInterval, resets: TimeInterval? = 3600) -> LimitReading {
            .init(source: .claudePlan, kind: k, window: k == "session" ? .session : .weekly, percent: p, resetsAt: resets.map { testNow + $0 }, capturedAt: testNow + at)
        }
        try store.save(.init(limits: [l("session", 10, at: -600), l("weekly_all", 20, at: -600)]))
        try store.save(.init(limits: [l("session", 30, at: -60)]))
        let s = try store.snapshot(now: testNow, statuses: [:])
        #expect(s.limits.map(\.percent) == [30])
        #expect(s.limitHistory.count == 3)
        #expect(try store.snapshot(now: testNow + 3601, statuses: [:]).currentLimits.isEmpty)
    }
    @Test func recomputesEstimatesWhenPricesChange() throws {
        let store = try MonitorStore(inMemory: ())
        try store.save(.init(records: [.init(source: .claudeCode, key: "a", timestamp: testNow, day: "2026-12-20", model: "m", tokens: .init(input: 1), estimatedCost: 1)]))
        try store.applyPricing(version: "x") { _ in 9 }
        try store.applyPricing(version: "x") { _ in 100 }
        #expect(try store.snapshot(now: testNow, statuses: [:]).daily.first?.estimatedCost == 9)
    }
    @Test func billedTotalsKeepCurrenciesApart() {
        let s = DashboardSnapshot(billed: [.init(source: .claudeAdmin, day: "2026-12-02", item: "a", amount: 1, currency: "USD"),
                                           .init(source: .claudeAdmin, day: "2026-12-03", item: "b", amount: 2, currency: "EUR"),
                                           .init(source: .claudeAdmin, day: "2026-11-30", item: "c", amount: 50, currency: "USD")])
        #expect(s.billedTotals(from: "2026-12-01") == ["USD": 1, "EUR": 2])
    }
    @Test func aFailingAdapterDoesNotStopTheOthers() async throws {
        struct Bad: UsageAdapter {
            let source = UsageSource.claudeAdmin, minimumInterval: TimeInterval = 0
            func collect(into: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState { throw AdapterError("x") }
        }
        let dir = try TempDir()
        try dir.write("a.jsonl", claudeLine())
        let service = MonitorService(store: try MonitorStore(inMemory: ()), adapters: [Bad(), ClaudeCodeAdapter(roots: [dir.url])])
        let s = try await service.refresh(config, force: true, now: testNow)
        #expect(s.status(.claudeAdmin).state == .failed("x"))
        #expect(s.status(.claudeCode) == .init(state: .connected, lastSuccess: testNow))
    }
    @Test func followingOneSourceLeavesTheOthersAlone() async throws {
        struct Counting: UsageAdapter {
            let source = UsageSource.claudePlan, minimumInterval: TimeInterval = 0
            func collect(into: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState { throw AdapterError("must not run") }
        }
        let dir = try TempDir()
        try dir.write("a.jsonl", claudeLine())
        let service = MonitorService(store: try MonitorStore(inMemory: ()), adapters: [Counting(), ClaudeCodeAdapter(roots: [dir.url])])
        let s = try await service.refresh(config, force: false, only: .claudeCode, now: testNow)
        #expect(s.status(.claudePlan).state == .notConfigured)
        #expect(s.latestModel(now: testNow) != nil)
    }
    @Test func dayKeysCrossDaylightSaving() {
        let lisbon = TimeZone(identifier: "Europe/Lisbon")!
        #expect(Days.last(3, endingAt: ISO8601.parse("2026-10-26T00:30:00Z")!, in: lisbon) == ["2026-10-24", "2026-10-25", "2026-10-26"])
    }
}
