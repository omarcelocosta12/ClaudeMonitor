import Foundation

/// Runs the adapters, remembers how each one went and reads snapshots back.
public actor MonitorService {
    public nonisolated let store: MonitorStore
    private let adapters: [any UsageAdapter]
    private var statuses: [UsageSource: SourceStatus]
    private var lastRun: [UsageSource: Date] = [:]
    private var lastPrune: Date?

    public init(store: MonitorStore, adapters: [any UsageAdapter]) {
        self.store = store
        self.adapters = adapters
        let last = (try? store.lastSuccess()) ?? [:]
        statuses = last.mapValues { SourceStatus(state: .connected, lastSuccess: $0) }
    }

    public func snapshot(now: Date = .now) throws -> DashboardSnapshot { try store.snapshot(now: now, statuses: statuses) }

    /// `force` skips the per-source minimum interval, for manual refreshes and changed settings.
    /// `only` limits the work to one source, for cheap updates while the popover is open.
    public func refresh(_ configuration: MonitorConfiguration, force: Bool, only: UsageSource? = nil, now: Date = .now) async throws -> DashboardSnapshot {
        let store = store
        let due = adapters.filter { a in if let only { return a.source == only }; return force || lastRun[a.source].map { now.timeIntervalSince($0) >= a.minimumInterval } ?? true }
        for a in due { lastRun[a.source] = now }
        await withTaskGroup(of: (UsageSource, ConnectionState).self) { group in
            for a in due {
                group.addTask {
                    do { return (a.source, try await a.collect(into: store, configuration: configuration, now: now)) }
                    catch let e as AdapterError { return (a.source, .failed(e.message)) }
                    catch { return (a.source, .failed("Something went wrong while reading this source.")) }
                }
            }
            for await (source, state) in group {
                var s = statuses[source] ?? SourceStatus(state: state)
                s.state = state
                if state == .connected { s.lastSuccess = now; try? store.recordSuccess(source, at: now) }
                statuses[source] = s
            }
        }
        if lastPrune.map({ now.timeIntervalSince($0) > 86400 }) ?? true {
            let day = configuration.retentionDays > 0 ? Days.key(now.addingTimeInterval(-Double(configuration.retentionDays) * 86400)) : ""
            try store.prune(before: day, limitsBefore: now.addingTimeInterval(-90 * 86400))
            lastPrune = now
        }
        return try snapshot(now: now)
    }

    public func eraseHistory() throws {
        try store.eraseAll()
        statuses = [:]
        lastRun = [:]
    }

    public func forget(_ source: UsageSource) throws {
        try store.erase(source)
        statuses[source] = nil
        lastRun[source] = nil
    }
}
