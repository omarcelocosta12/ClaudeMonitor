import Foundation
import MonitorCore

enum Format {
    static let locale = Locale(identifier: "pt_PT")

    static func number(_ v: Double, digits: Int) -> String {
        v.formatted(.number.precision(.fractionLength(0...digits)).locale(locale))
    }

    /// 842 · 12,9 mil · 3,4 M · 1,2 mil M
    static func tokens(_ n: Int) -> String {
        let v = Double(n)
        switch v {
        case ..<1_000: return "\(n)"
        case ..<999_500: return number(v / 1_000, digits: v < 99_950 ? 1 : 0) + " mil"
        case ..<999_500_000: return number(v / 1_000_000, digits: v < 99_950_000 ? 1 : 0) + " M"
        default: return number(v / 1_000_000_000, digits: 1) + " mil M"
        }
    }

    static func full(_ n: Int) -> String { n.formatted(.number.locale(locale)) }

    static func money(_ v: Double, _ currency: String = "USD") -> String {
        v.formatted(.currency(code: currency.uppercased()).precision(.fractionLength(v != 0 && v < 1000 ? 2 : 0)).locale(locale))
    }

    static func money(_ totals: [String: Double]) -> String {
        totals.sorted { $0.key < $1.key }.map { money($0.value, $0.key) }.joined(separator: " + ")
    }

    static func percent(_ v: Double) -> String { number(v, digits: 0) + "%" }

    static func remaining(until date: Date, from now: Date) -> String {
        let m = max(0, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
        if m < 60 { return "\(m) min" }
        if m < 24 * 60 { return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min" }
        let d = m / 1440, h = m % 1440 / 60
        return h == 0 ? "\(d) d" : "\(d) d \(h) h"
    }

    static func ago(_ date: Date, from now: Date) -> String {
        let s = now.timeIntervalSince(date)
        return s < 60 ? "agora mesmo" : "há " + remaining(until: now, from: date.addingTimeInterval(59))
    }

    static func dateTime(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().locale(locale))
    }
    static func hour(_ d: Date) -> String { d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(locale)) }
    static func day(_ key: String) -> String {
        Days.date(key)?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)) ?? key
    }

    /// `claude-opus-5-6` -> `Opus 5.6`. Unknown shapes are shown as they come.
    static func model(_ id: String) -> String {
        guard id.hasPrefix("claude-") else { return id }
        let p = id.dropFirst(7).split(separator: "-").filter { $0.count < 8 || Int($0) == nil }
        let words = p.filter { Int($0) == nil }.map { $0.capitalized }, nums = p.filter { Int($0) != nil }
        return (words + (nums.isEmpty ? [] : [nums.joined(separator: ".")])).joined(separator: " ")
    }
}

extension UsageSource {
    var title: String {
        switch self {
        case .claudeCode: "Claude Code neste Mac"
        case .claudePlan: "Limites do plano Claude"
        case .claudeAdmin: "API da Anthropic"
        }
    }
}

extension Period {
    var short: String { switch self { case .day: "24 h"; case .week: "7 d"; case .month: "30 d"; case .quarter: "90 d" } }
    var long: String {
        switch self { case .day: "Últimas 24 horas"; case .week: "Últimos 7 dias"; case .month: "Últimos 30 dias"; case .quarter: "Últimos 90 dias" }
    }
}

extension LimitReading {
    var title: String {
        switch window {
        case .session: "Sessão"
        case .weekly: "Semana"
        case .weeklyScoped(let scope): scope.map { "Semana · \($0)" } ?? "Semana (modelo)"
        case .other(let name): name
        }
    }
}
