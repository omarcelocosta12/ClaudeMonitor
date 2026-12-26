import Foundation

/// Day keys in `yyyy-MM-dd`. They sort as text and carry no time zone of their own.
public enum Days {
    private static func calendar(_ zone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    public static func key(_ date: Date, in zone: TimeZone = .current) -> String {
        let c = calendar(zone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func date(_ key: String, in zone: TimeZone = .current) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar(zone).date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// The last `count` day keys, oldest first, ending on the day that contains `now`.
    public static func last(_ count: Int, endingAt now: Date, in zone: TimeZone = .current) -> [String] {
        let c = calendar(zone)
        let today = c.startOfDay(for: now)
        return (0..<count).reversed().compactMap { c.date(byAdding: .day, value: -$0, to: today).map { key($0, in: zone) } }
    }

    public static let utc = TimeZone(identifier: "UTC")!
}

public enum ISO8601 {
    public static func parse(_ s: String) -> Date? {
        (try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(s, strategy: .iso8601))
    }
    public static func string(_ d: Date) -> String { d.formatted(.iso8601) }
}
