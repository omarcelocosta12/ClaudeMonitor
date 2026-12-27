import Foundation
import MonitorCore

/// `UIPreview --bench <copy of the database>`: time of the work the app repeats.
enum Bench {
    static func run(_ path: String) async throws {
        let store = try MonitorStore(url: URL(fileURLWithPath: path)), service = MonitorService(store: store, adapters: [ClaudeCodeAdapter()])
        let clock = ContinuousClock()
        _ = try await service.refresh(.init(), force: true)
        for (name, work) in [("snapshot", { _ = try await service.snapshot() }), ("follow, nothing new", { _ = try await service.refresh(.init(), force: false, only: .claudeCode) })] as [(String, () async throws -> Void)] {
            var times: [Duration] = []
            for _ in 0..<20 { times.append(try await clock.measure { try await work() }) }
            print(name, "median", times.sorted()[10], "max", times.max()!)
        }
    }
}
