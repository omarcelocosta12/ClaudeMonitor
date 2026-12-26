import Foundation

public struct MonitorConfiguration: Sendable, Equatable {
    public var claudePlanEnabled: Bool
    public var retentionDays: Int
    public init(claudePlanEnabled: Bool = false, retentionDays: Int = 365) {
        self.claudePlanEnabled = claudePlanEnabled; self.retentionDays = retentionDays
    }
}

/// One data source. Adapters never see each other: a failure in one leaves the rest untouched.
public protocol UsageAdapter: Sendable {
    var source: UsageSource { get }
    /// Shortest time between automatic runs. A manual refresh ignores it.
    var minimumInterval: TimeInterval { get }
    func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState
}

public struct AdapterError: LocalizedError, Equatable {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
