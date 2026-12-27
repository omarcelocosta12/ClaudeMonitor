import Foundation
import MonitorCore

/// Imports this Mac's real history into a throwaway database and prints totals, to compare with an independent count.
enum LiveCheck {
    static func run() async throws {
        let store = try MonitorStore(inMemory: ()), config = MonitorConfiguration(), clock = ContinuousClock()
        let adapter = ClaudeCodeAdapter()
        let first = try await clock.measure { _ = try await adapter.collect(into: store, configuration: config, now: .now) }
        let second = try await clock.measure { _ = try await adapter.collect(into: store, configuration: config, now: .now) }
        var usage = rusage(); getrusage(RUSAGE_SELF, &usage)
        let s = try store.snapshot(now: .now, statuses: [:])
        for (model, rows) in Dictionary(grouping: s.daily.filter { $0.source == .claudeCode }, by: \.model).sorted(by: { $0.key < $1.key }) {
            let t = rows.reduce(TokenCounts()) { $0 + $1.tokens }
            print(model, rows.reduce(0) { $0 + $1.requests }, t.input, t.cacheWrite, t.cacheRead, t.output, String(format: "%.2f", rows.reduce(0) { $0 + $1.estimatedCost }))
        }
        // Read-only and free: the tool answers /usage without a model turn.
        let gemini = try MonitorStore(inMemory: ())
        print("gemini", try await GeminiAdapter().collect(into: gemini, configuration: .init(geminiEnabled: true), now: .now))
        for l in try gemini.snapshot(now: .now, statuses: [:]).limits { print("  ", l.kind, "\(l.percent.rounded())% used", l.window) }
        print("first import \(first), next \(second), peak \(usage.ru_maxrss / 1_048_576) MB")
    }
}
