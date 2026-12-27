import Foundation

public struct MonitorConfiguration: Sendable, Equatable {
    public var claudePlanEnabled: Bool
    public var chatGPTEnabled: Bool
    public var geminiEnabled: Bool
    public var retentionDays: Int
    public init(claudePlanEnabled: Bool = false, chatGPTEnabled: Bool = false, geminiEnabled: Bool = false, retentionDays: Int = 365) {
        self.claudePlanEnabled = claudePlanEnabled; self.chatGPTEnabled = chatGPTEnabled; self.geminiEnabled = geminiEnabled; self.retentionDays = retentionDays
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
