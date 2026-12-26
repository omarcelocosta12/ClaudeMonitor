import Foundation
import Testing
@testable import MonitorCore

struct FakeSecrets: SecretReading {
    var values: [Secret: String] = [:]
    func read(_ s: Secret) throws -> String? { values[s] }
}

/// Answers requests from a closure and records them.
final class FakeServer: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [URLRequest] = []
    var requests: [URLRequest] { lock.withLock { log } }
    let answer: @Sendable (URL) -> (Int, String)
    init(_ answer: @escaping @Sendable (URL) -> (Int, String)) { self.answer = answer }
    var client: HTTPClient {
        HTTPClient { r in
            self.lock.withLock { self.log.append(r) }
            let (code, body) = self.answer(r.url!)
            return (Data(body.utf8), HTTPURLResponse(url: r.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
    }
}

@Suite struct AnthropicAdminTests {
    let secrets = FakeSecrets(values: [.anthropicAdminKey: "test-key"])
    static let usage = #"{"data":[{"starting_at":"2026-12-19T00:00:00Z","ending_at":"2026-12-20T00:00:00Z","results":[{"model":"claude-opus-5-5","uncached_input_tokens":1500,"cache_creation":{"ephemeral_1h_input_tokens":10,"ephemeral_5m_input_tokens":20},"cache_read_input_tokens":200,"output_tokens":500,"server_tool_use":{"web_search_requests":10}}]},{"starting_at":"2026-12-20T00:00:00Z","ending_at":"2026-12-21T00:00:00Z","results":[]}],"has_more":false,"next_page":null}"#

    @Test func readsUsageAndConvertsCents() async throws {
        let server = FakeServer { url in
            if url.path.hasSuffix("messages") { return (200, Self.usage) }
            let second = url.query()!.contains("page=p2")
            return (200, #"{"data":[{"starting_at":"2026-12-19T00:00:00Z","results":[{"amount":"\#(second ? "100" : "123.78912")","currency":"USD","description":"Tokens"}]}],"has_more":\#(!second),"next_page":\#(second ? "null" : "\"p2\"")}"#)
        }
        let store = try MonitorStore(inMemory: ())
        #expect(try await AnthropicAdminAdapter(secrets: secrets, http: server.client).collect(into: store, configuration: config, now: testNow) == .connected)
        let s = try store.snapshot(now: testNow, statuses: [:])
        #expect(s.daily.first?.tokens == .init(input: 1500, cacheWrite5m: 20, cacheWrite1h: 10, cacheRead: 200, output: 500))
        #expect(s.daily.first?.requests == 0)
        #expect(abs(s.billedTotals(from: "2026-12-01")["USD"]! - 2.2378912) < 1e-9)
        #expect(server.requests.count == 3)
        #expect(server.requests.allSatisfy { $0.value(forHTTPHeaderField: "x-api-key") == "test-key" && !$0.url!.absoluteString.contains("test-key") })
    }
    @Test func explainsRefusals() async throws {
        for (code, text) in [(401, "Credencial recusada"), (403, "A chave não é de administração"), (503, "Serviço indisponível (503)")] {
            let a = AnthropicAdminAdapter(secrets: secrets, http: FakeServer { _ in (code, "{}") }.client)
            await #expect(throws: AdapterError(text)) { _ = try await a.collect(into: MonitorStore(inMemory: ()), configuration: config, now: testNow) }
        }
    }
    @Test func makesNoRequestWithoutAKey() async throws {
        let server = FakeServer { _ in (200, "{}") }
        #expect(try await AnthropicAdminAdapter(secrets: FakeSecrets(), http: server.client).collect(into: MonitorStore(inMemory: ()), configuration: config, now: testNow) == .notConfigured)
        #expect(server.requests.isEmpty)
    }
    @Test func aSecondRunReadsAShortWindowAndDoesNotAddUp() async throws {
        let server = FakeServer { url in (200, url.path.hasSuffix("messages") ? Self.usage : #"{"data":[{"starting_at":"2026-12-19T00:00:00Z","results":[{"amount":"100","currency":"USD"}]}],"has_more":false}"#) }
        let store = try MonitorStore(inMemory: ()), service = MonitorService(store: store, adapters: [AnthropicAdminAdapter(secrets: secrets, http: server.client)])
        _ = try await service.refresh(config, force: true, now: testNow)
        let s = try await service.refresh(config, force: true, now: testNow)
        #expect(s.billedTotals(from: "2026-12-01") == ["USD": 1])
        #expect(s.daily.first?.tokens.output == 500)
        #expect(server.requests.last!.url!.query()!.contains("starting_at=2026-12-18"))
        #expect(server.requests.first!.url!.query()!.contains("starting_at=2026-09-22"))
        let soon = try await service.refresh(config, force: false, now: testNow + 60)
        #expect(server.requests.count == 4 && soon.status(.claudeAdmin).state == .connected)
    }
}
