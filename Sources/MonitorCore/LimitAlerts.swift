import Foundation

public struct LimitAlert: Equatable, Sendable {
    public enum Level: Int, Sendable { case warning = 1, critical = 2 }
    public var limit: LimitReading
    public var level: Level
    public var key: String
}

/// Decides which limits deserve a notification. Each level fires once per window.
public enum LimitAlerts {
    public static func evaluate(_ limits: [LimitReading], warn: Double, critical: Double, sent: Set<String>, now: Date) -> [LimitAlert] {
        limits.compactMap { l in
            guard !l.isExpired(at: now) else { return nil }
            let level: LimitAlert.Level
            if l.percent >= critical { level = .critical } else if l.percent >= warn { level = .warning } else { return nil }
            // Providers restate the reset time with a few seconds of drift, so windows are told apart loosely.
            let window = l.resetsAt.map { String(Int(($0.timeIntervalSince1970 / 1800).rounded())) } ?? Days.key(now)
            func key(_ v: LimitAlert.Level) -> String { "\(l.id)|\(window)|\(v.rawValue)" }
            // A warning after its critical alert would be noise.
            guard !sent.contains(key(level)), !(level == .warning && sent.contains(key(.critical))) else { return nil }
            return LimitAlert(limit: l, level: level, key: key(level))
        }
    }
}
