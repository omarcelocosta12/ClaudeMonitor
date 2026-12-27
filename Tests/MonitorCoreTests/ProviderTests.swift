import Foundation
import Testing
@testable import MonitorCore

@Suite struct ProviderTests {
    /// A stand-in for a command line tool.
    func tool(_ dir: TempDir, _ name: String, _ script: String) throws -> URL {
        let f = try dir.write(name, "#!/bin/sh\n" + script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        return f
    }
    static let agy = #"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.92,"reset_time":"2026-12-27T15:54:13Z"},{"id":"gemini-5h","window":"5h","remaining_fraction":0.68,"reset_time":"2026-12-20T14:54:13Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","window":"weekly","remaining_fraction":0.5},{"id":"3p-5h","window":"5h"}]}]}}}"#

    @Test func geminiReportsWhatIsUsed() async throws {
        let dir = try TempDir(), store = try MonitorStore(inMemory: ())
        let bin = try tool(dir, "agy", "cat <<'E'\n\(Self.agy)\nE\n")
        #expect(try await GeminiAdapter(binaries: [bin]).collect(into: store, configuration: .init(geminiEnabled: true), now: testNow) == .connected)
        let s = try store.snapshot(now: testNow, statuses: [:]), l = s.currentLimits(of: .gemini)
        #expect(l.first { $0.window == .session }.map { $0.percent.rounded() } == 32)
        #expect(l.first { $0.window == .weekly }.map { $0.percent.rounded() } == 8)
        // A missing fraction is unknown, so the limit is left out.
        #expect(l.count == 3)
        #expect(s.tightestLimit(of: .gemini)?.window == .session)
        // Other services never move Claude's figure.
        #expect(s.tightestLimit == nil)
    }
    @Test func theMenuBarShowsTheWeekOfUpToThreeServices() {
        func l(_ s: UsageSource, _ w: LimitReading.Window, _ p: Double) -> LimitReading { .init(source: s, kind: "\(w)", window: w, percent: p, resetsAt: nil, capturedAt: testNow) }
        let s = DashboardSnapshot(generatedAt: testNow, limits: [l(.claudePlan, .session, 90), l(.claudePlan, .weekly, 20), l(.elevenLabs, .other("Credits"), 40)])
        #expect(s.menuBarLimit(of: .claude)?.percent == 20)
        #expect(s.menuBarLimit(of: .elevenLabs)?.percent == 40)
        #expect(s.menuBarLimit(of: .gemini) == nil)
        let all = Provider.allCases
        #expect(Provider.inMenuBar(chosen: nil, connected: all) == [.claude, .chatGPT])
        #expect(Provider.inMenuBar(chosen: all, connected: all).count == 3)
        #expect(Provider.inMenuBar(chosen: [.gemini, .claude], connected: all) == [.claude, .gemini])
        #expect(Provider.inMenuBar(chosen: [.gemini], connected: [.claude]) == [])
        #expect(Provider.inMenuBar(chosen: [], connected: all) == [])
    }
    @Test func sourcesStayOffUntilTurnedOn() async throws {
        let dir = try TempDir(), store = try MonitorStore(inMemory: ())
        let bin = try tool(dir, "never", "touch \"\(dir.url.path)/ran\"\n")
        #expect(try await GeminiAdapter(binaries: [bin]).collect(into: store, configuration: .init(), now: testNow) == .notConfigured)
        #expect(try await ChatGPTAdapter(binaries: [bin]).collect(into: store, configuration: .init(), now: testNow) == .notConfigured)
        #expect(try await ElevenLabsAdapter(secrets: FakeSecrets()).collect(into: store, configuration: .init(), now: testNow) == .notConfigured)
        #expect(!FileManager.default.fileExists(atPath: dir.url.appending(path: "ran").path))
    }
    @Test func chatGPTAnswersThroughTheAppServer() async throws {
        let dir = try TempDir(), store = try MonitorStore(inMemory: ())
        // Waits for the third line, sends a notification first, and stays open as the real server does.
        let bin = try tool(dir, "codex", """
            read a; echo '{"id":0,"result":{}}'; read b; read c
            case "$c" in *account/rateLimits/read*) ;; *) exit 1;; esac
            echo '{"method":"account/updated","params":{}}'
            echo '{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":12,"windowDurationMins":300,"resetsAt":1797775200},"secondary":{"usedPercent":40.5,"windowDurationMins":10080,"resetsAt":null}},"rateLimitsByLimitId":null}}'
            read d
            """)
        #expect(try await ChatGPTAdapter(binaries: [bin]).collect(into: store, configuration: .init(chatGPTEnabled: true), now: testNow) == .connected)
        let l = try store.snapshot(now: testNow, statuses: [:]).limits
        #expect(l.first { $0.window == .session }?.percent == 12)
        #expect(l.first { $0.window == .weekly }?.percent == 40.5)
    }
    @Test func chatGPTWithoutSignInOrSupport() async throws {
        let dir = try TempDir(), store = try MonitorStore(inMemory: ()), on = MonitorConfiguration(chatGPTEnabled: true)
        let signedOut = try tool(dir, "out", #"read a; read b; read c; echo '{"id":1,"error":{"code":-32600,"message":"not signed in"}}'; read d"#)
        guard case .noData = try await ChatGPTAdapter(binaries: [signedOut]).collect(into: store, configuration: on, now: testNow) else { Issue.record("expected no data"); return }
        let old = try tool(dir, "old", "exit 2")
        await #expect(throws: AdapterError.self) { try await ChatGPTAdapter(binaries: [old]).collect(into: store, configuration: on, now: testNow) }
        guard case .noData = try await ChatGPTAdapter(binaries: []).collect(into: store, configuration: on, now: testNow) else { Issue.record("expected no data"); return }
    }
    @Test func elevenLabsKeepsTheAmountAndSendsTheKeyOnlyAsAHeader() async throws {
        let server = FakeServer { _ in (200, #"{"tier":"creator","character_count":12500,"character_limit":100000,"next_character_count_reset_unix":1798000000}"#) }
        let store = try MonitorStore(inMemory: ())
        let a = ElevenLabsAdapter(secrets: FakeSecrets(values: [.elevenLabsKey: "test-key"]), http: server.client)
        #expect(try await a.collect(into: store, configuration: .init(), now: testNow) == .connected)
        let l = try store.snapshot(now: testNow, statuses: [:]).tightestLimit(of: .elevenLabs)
        #expect(l?.percent == 12.5)
        #expect(l?.amount == .init(used: 12500, total: 100000))
        #expect(server.requests.first?.value(forHTTPHeaderField: "xi-api-key") == "test-key")
        #expect(server.requests.first?.url?.absoluteString.contains("test-key") == false)
    }
}
