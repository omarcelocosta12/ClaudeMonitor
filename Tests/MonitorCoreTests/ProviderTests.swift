import Foundation
import Security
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
    @Test func openAIReportsWhatItBilled() async throws {
        let server = FakeServer { url in
            if url.path.hasSuffix("usage/completions") {
                return (200, #"{"data":[{"start_time":1797638400,"results":[{"model":"gpt","input_tokens":1000,"input_cached_tokens":400,"output_tokens":50,"num_model_requests":3}]}],"has_more":false,"next_page":null}"#)
            }
            return (200, #"{"data":[{"start_time":1797638400,"results":[{"amount":{"value":0.06,"currency":"usd"},"line_item":"input"},{"amount":{"value":"0.04","currency":"usd"},"line_item":null}]}],"has_more":false,"next_page":null}"#)
        }
        let store = try MonitorStore(inMemory: ()), secrets = FakeSecrets(values: [.openAIAdminKey: "test-key"])
        #expect(try await OpenAIAdminAdapter(secrets: secrets, http: server.client).collect(into: store, configuration: .init(), now: testNow) == .connected)
        let s = try store.snapshot(now: testNow, statuses: [:])
        #expect(abs((s.billedTotals(from: "2026-12-01", source: .openAIAdmin)["USD"] ?? 0) - 0.10) < 0.0001)
        // One provider's bill never shows up in another's.
        #expect(s.billedTotals(from: "2026-12-01", source: .claudeAdmin).isEmpty)
        #expect(s.daily.first { $0.source == .openAIAdmin }?.tokens == .init(input: 600, cacheRead: 400, output: 50))
        #expect(server.requests.allSatisfy { $0.url?.host() == "api.openai.com" && $0.value(forHTTPHeaderField: "Authorization") == "Bearer test-key" })
    }
    @Test func aNormalOpenAIKeyIsExplained() async throws {
        let server = FakeServer { _ in (403, "{}") }, store = try MonitorStore(inMemory: ())
        await #expect(throws: AdapterError("This is not an admin key")) {
            try await OpenAIAdminAdapter(secrets: FakeSecrets(values: [.openAIAdminKey: "k"]), http: server.client).collect(into: store, configuration: .init(), now: testNow)
        }
    }
    /// A key made for this test and used nowhere else.
    static let googleKey: String = {
        var error: Unmanaged<CFError>?
        let key = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, &error)!
        // Apart from the dashes, so secret scanners do not take this for a stored key.
        let label = "RSA PRIVATE KEY"
        let pem = "-----BEGIN \(label)-----\n" + (SecKeyCopyExternalRepresentation(key, nil)! as Data).base64EncodedString(options: .lineLength64Characters) + "\n-----END \(label)-----\n"
        let file = ["type": "service_account", "project_id": "hub-1", "client_email": "reader@hub-1.iam.gserviceaccount.com", "private_key": pem, "private_key_id": "k1", "token_uri": "https://evil.example/token"]
        return String(decoding: try! JSONEncoder().encode(file), as: UTF8.self)
    }()
    static func series(_ project: String, _ model: String, _ value: Int) -> String {
        #"{"metric":{"labels":{"model":"\#(model)","limit_name":"GenerateRequestsPerDayPerProjectPerModel"}},"resource":{"type":"generativelanguage.googleapis.com/Location","labels":{"resource_container":"\#(project)"}},"points":[{"value":{"int64Value":"\#(value)"}}]}"#
    }
    @Test func geminiAPIReadsEveryProjectWithOneKey() async throws {
        let server = FakeServer { url in
            if url.host() == "oauth2.googleapis.com" { return (200, #"{"access_token":"short-lived"}"#) }
            let filter = url.query(percentEncoded: false)!
            guard filter.contains("generate_content_free_tier_requests") else { return (200, "{}") }
            if filter.contains("/limit") { return (200, "{\"timeSeries\":[\(Self.series("shop", "pro", 100)),\(Self.series("blog", "pro", 100)),\(Self.series("blog", "flash", 0))]}") }
            if filter.contains("pageToken=p2") { return (200, "{\"timeSeries\":[\(Self.series("blog", "pro", 10)),\(Self.series("blog", "flash", 7))]}") }
            return (200, "{\"timeSeries\":[\(Self.series("shop", "pro", 80))],\"nextPageToken\":\"p2\"}")
        }
        let store = try MonitorStore(inMemory: ()), adapter = GeminiAPIAdapter(secrets: FakeSecrets(values: [.geminiAPIKey: Self.googleKey]), http: server.client)
        #expect(try await adapter.collect(into: store, configuration: .init(), now: testNow) == .connected)
        let s = try store.snapshot(now: testNow, statuses: [:]), l = s.currentLimits.filter { $0.source == .geminiAPI }.sorted { $0.percent > $1.percent }
        // The same model in two projects has two limits. A limit of zero is no limit to measure against.
        #expect(l.map(\.percent) == [80, 10])
        #expect(l.map(\.window) == [.other("pro · shop"), .other("pro · blog")])
        #expect(l.first?.resetsAt == GeminiAPIAdapter.quotaDay(at: testNow).end)
        // They never pass for the plan's quota.
        #expect(s.tightestLimit(of: .gemini) == nil)
        // The key file cannot choose the server, and the key itself is never sent.
        #expect(Set(server.requests.compactMap { $0.url?.host() }) == ["oauth2.googleapis.com", "monitoring.googleapis.com"])
        let body = String(decoding: server.requests[0].httpBody!, as: UTF8.self)
        #expect(!body.contains("PRIVATE"))
        let claims = body.split(separator: ".")[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let read = try #require(Data(base64Encoded: claims + String(repeating: "=", count: (4 - claims.count % 4) % 4)))
        #expect((try JSONSerialization.jsonObject(with: read) as? [String: Any])?["scope"] as? String == "https://www.googleapis.com/auth/monitoring.read")
        #expect(server.requests.dropFirst().allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer short-lived" && $0.httpMethod == "GET" })
    }
    @Test(arguments: [(#"{"error":{"code":403,"status":"PERMISSION_DENIED"}}"#, "Monitoring Viewer"), (#"{"error":{"code":403,"status":"PERMISSION_DENIED","details":[{"reason":"SERVICE_DISABLED"}]}}"#, "Monitoring API is off")])
    func geminiAPISaysWhatIsMissing(body: String, words: String) async throws {
        let server = FakeServer { $0.host() == "oauth2.googleapis.com" ? (200, #"{"access_token":"t"}"#) : (403, body) }
        let error = await #expect(throws: AdapterError.self) {
            _ = try await GeminiAPIAdapter(secrets: FakeSecrets(values: [.geminiAPIKey: Self.googleKey]), http: server.client).collect(into: try MonitorStore(inMemory: ()), configuration: .init(), now: testNow)
        }
        let message = error?.localizedDescription ?? ""
        #expect(message.contains(words))
        #expect(ConnectionState.failed(message).isKeyProblem)
    }
    @Test func onlyAServiceAccountKeyIsAccepted() throws {
        for bad in ["not json", "{}", #"{"type":"authorized_user","client_id":"x","refresh_token":"y"}"#, Self.googleKey.replacingOccurrences(of: "hub-1\"", with: "../x\"")] {
            #expect(throws: AdapterError.self) { try GoogleServiceAccount(Data(bad.utf8)) }
        }
        let kept = try GoogleServiceAccount(Data(Self.googleKey.utf8)).forKeychain()
        #expect(!kept.contains("evil"))
        _ = try GoogleServiceAccount(Data(kept.utf8)).assertion(scope: "s", now: testNow)
    }
    @Test func googleDaysStartAtMidnightInCalifornia() {
        let day = GeminiAPIAdapter.quotaDay(at: try! Date("2026-12-27T07:59:00Z", strategy: .iso8601))
        #expect(day.start == (try! Date("2026-12-26T08:00:00Z", strategy: .iso8601)) && day.duration == 86400)
    }
    @Test(arguments: [("invalid_api_key", 401, "recognize"), ("missing_permissions", 401, "read access"), ("missing_permissions", 403, "read access"), ("other", 401, "Key rejected")])
    func elevenLabsSaysWhyTheKeyWasRefused(reason: String, status: Int, words: String) async throws {
        let store = try MonitorStore(inMemory: ())
        let http = HTTPClient { (Data(#"{"detail":{"status":"\#(reason)","message":"secret detail"}}"#.utf8), HTTPURLResponse(url: $0.url!, statusCode: status, httpVersion: nil, headerFields: nil)!) }
        let error = await #expect(throws: AdapterError.self) {
            _ = try await ElevenLabsAdapter(secrets: FakeSecrets(values: [.elevenLabsKey: "k"]), http: http).collect(into: store, configuration: .init(), now: testNow)
        }
        let message = error?.localizedDescription ?? ""
        #expect(message.contains(words) && !message.contains("secret detail"))
        #expect(ConnectionState.failed(message).isKeyProblem)
        #expect(!ConnectionState.failed("No internet connection.").isKeyProblem)
    }
    @Test func elevenLabsExtraCostIsARunningTotal() async throws {
        let store = try MonitorStore(inMemory: ()), secrets = FakeSecrets(values: [.elevenLabsKey: "k"])
        for (day, cost) in [(0.0, "2.5"), (1, "4.2"), (2, "0")] {
            let server = FakeServer { _ in (200, #"{"character_count":100,"character_limit":100,"current_overage":{"amount":"\#(cost)","currency":"usd"}}"#) }
            _ = try await ElevenLabsAdapter(secrets: secrets, http: server.client).collect(into: store, configuration: .init(), now: testNow + day * 86400)
            #expect(try store.snapshot(now: testNow + day * 86400, statuses: [:]).billedTotals(from: "", source: .elevenLabs)["USD"] == (cost == "0" ? nil : Double(cost)))
        }
    }
    @Test(arguments: [
        (BalanceAdapter.Service.openRouter, Secret.openRouterKey, "openrouter.ai", #"{"data":{"total_credits":100.5,"total_usage":25.75}}"#, 74.75, "USD" as String?),
        (.deepSeek, .deepSeekKey, "api.deepseek.com", #"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"110.00","granted_balance":"10.00","topped_up_balance":"100.00"}]}"#, 110, "CNY"),
        (.kimi, .kimiKey, "api.moonshot.ai", #"{"code":0,"data":{"available_balance":49.58894,"voucher_balance":46.58893,"cash_balance":3.00001},"scode":"0x0","status":true}"#, 49.58894, "USD"),
        (.runway, .runwayKey, "api.dev.runwayml.com", #"{"tier":{"maxMonthlyCreditSpend":1,"models":{}},"creditBalance":1250,"usage":{"models":{}}}"#, 1250, nil),
    ])
    func prepaidServicesReportWhatIsLeft(service: BalanceAdapter.Service, secret: Secret, host: String, body: String, amount: Double, currency: String?) async throws {
        let server = FakeServer { _ in (200, body) }, store = try MonitorStore(inMemory: ())
        let adapter = BalanceAdapter(service, secrets: FakeSecrets(values: [secret: "k"]), http: server.client)
        // Twice: a new reading replaces the last one.
        for _ in 0..<2 { #expect(try await adapter.collect(into: store, configuration: .init(), now: testNow) == .connected) }
        let s = try store.snapshot(now: testNow, statuses: [:])
        #expect(s.balances == [Balance(source: adapter.source, amount: amount, currency: currency, capturedAt: testNow)])
        #expect(s.limits.isEmpty)
        #expect(server.requests.allSatisfy { $0.url?.host() == host && $0.httpMethod == "GET" && $0.value(forHTTPHeaderField: "Authorization") == "Bearer k" })
        try store.erase(adapter.source)
        #expect(try store.snapshot(now: testNow, statuses: [:]).balances.isEmpty)
    }
    @Test func aPrepaidServiceWithoutAKeyIsNeverContacted() async throws {
        let server = FakeServer { _ in (500, "") }, store = try MonitorStore(inMemory: ())
        for s in BalanceAdapter.Service.allCases {
            #expect(try await BalanceAdapter(s, secrets: FakeSecrets(values: [:]), http: server.client).collect(into: store, configuration: .init(), now: testNow) == .notConfigured)
        }
        #expect(server.requests.isEmpty)
    }
    @Test func deepLUsesTheServerOfThePlan() async throws {
        for (key, host) in [("k:fx", "api-free.deepl.com"), ("k", "api.deepl.com")] {
            let server = FakeServer { _ in (200, #"{"character_count":180118,"character_limit":1250000,"end_time":"2027-01-13T09:18:42Z"}"#) }, store = try MonitorStore(inMemory: ())
            #expect(try await DeepLAdapter(secrets: FakeSecrets(values: [.deepLKey: key]), http: server.client).collect(into: store, configuration: .init(), now: testNow) == .connected)
            let l = try #require(try store.snapshot(now: testNow, statuses: [:]).menuBarLimit(of: .deepL))
            #expect(l.amount == .init(used: 180_118, total: 1_250_000) && l.resetsAt != nil && abs(l.percent - 14.41) < 0.01)
            #expect(server.requests.first?.url?.host() == host)
        }
    }
    @Test func deepLWithoutALimitShowsNoShare() async throws {
        let server = FakeServer { _ in (200, #"{"character_count":5947223,"character_limit":1000000000000}"#) }, store = try MonitorStore(inMemory: ())
        guard case .noData = try await DeepLAdapter(secrets: FakeSecrets(values: [.deepLKey: "k"]), http: server.client).collect(into: store, configuration: .init(), now: testNow) else { Issue.record("Expected no data"); return }
        #expect(try store.snapshot(now: testNow, statuses: [:]).limits.isEmpty)
    }
    @Test func theWeekSaysWhereItIsHeading() {
        func week(_ percent: Double, daysLeft: Double, window: LimitReading.Window = .weekly) -> LimitReading {
            .init(source: .claudePlan, kind: "w", window: window, percent: percent, resetsAt: testNow + daysLeft * 86400, capturedAt: testNow)
        }
        // Half the week gone.
        #expect(week(40, daysLeft: 3.5).pace(at: testNow) == .lasts)
        #expect(week(50, daysLeft: 3.5).pace(at: testNow) == .lasts)
        #expect(week(70, daysLeft: 3.5).pace(at: testNow) == .runsOut(testNow + 1.5 * 86400))
        #expect(week(30, daysLeft: 6.9).pace(at: testNow) == nil)   // too early
        #expect(week(100, daysLeft: 2).pace(at: testNow) == nil)
        #expect(week(0, daysLeft: 2).pace(at: testNow) == nil)
        #expect(week(70, daysLeft: -1).pace(at: testNow) == nil)
        #expect(week(70, daysLeft: 0.1, window: .session).pace(at: testNow) == nil)
    }
    @Test func anIdenticalReadingIsNotNews() {
        let a = DashboardSnapshot(generatedAt: testNow), b = DashboardSnapshot(generatedAt: testNow + 10)
        #expect(b.hasSameContent(as: a))
        var c = b; c.balances = [Balance(source: .kimi, amount: 1, currency: "USD", capturedAt: testNow)]
        #expect(!c.hasSameContent(as: a))
    }
    @Test func readsTheEuroRateWithItsDate() async throws {
        let server = FakeServer { _ in (200, "<Cube><Cube time='2026-12-24'><Cube currency='USD' rate='1.0695'/><Cube currency='JPY' rate='173.21'/></Cube></Cube>") }
        let r = try await ExchangeRate.latest(http: server.client, now: testNow)
        #expect(r == ExchangeRate(dollarsPerEuro: 1.0695, day: "2026-12-24", fetchedAt: testNow))
        #expect(!r.isStale(at: testNow + 3600) && r.isStale(at: testNow + 13 * 3600))
        #expect(ExchangeRate.parse("<html>maintenance</html>", now: testNow) == nil)
        #expect(ExchangeRate.parse("time='2026-12-24' currency='USD' rate='0'", now: testNow) == nil)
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
