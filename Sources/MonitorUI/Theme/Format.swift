import Foundation
import MonitorCore
import SwiftUI

enum Format {
    static let locale = Locale(identifier: "en_GB")

    static func number(_ v: Double, digits: Int) -> String {
        v.formatted(.number.precision(.fractionLength(0...digits)).locale(locale))
    }

    /// 842 · 12.9K · 3.4M · 1.2B
    static func tokens(_ n: Int) -> String {
        let v = Double(n)
        switch v {
        case ..<1_000: return "\(n)"
        case ..<999_500: return number(v / 1_000, digits: v < 99_950 ? 1 : 0) + "K"
        case ..<999_500_000: return number(v / 1_000_000, digits: v < 99_950_000 ? 1 : 0) + "M"
        default: return number(v / 1_000_000_000, digits: 1) + "B"
        }
    }

    static func full(_ n: Int) -> String { n.formatted(.number.locale(locale)) }

    static func money(_ v: Double, _ currency: String = "USD") -> String {
        v.formatted(.currency(code: currency.uppercased()).precision(.fractionLength(v != 0 && v < 1000 ? 2 : 0)).locale(locale))
    }

    static func money(_ totals: [String: Double]) -> String {
        totals.sorted { $0.key < $1.key }.map { money($0.value, $0.key) }.joined(separator: " + ")
    }

    /// US$12.40, or 1,250 credits. `short` is for the menu bar.
    static func balance(_ b: Balance, short: Bool = false) -> String {
        guard let c = b.currency else { return short ? (b.amount < 10_000 ? full(Int(b.amount)) : tokens(Int(b.amount))) : "\(full(Int(b.amount))) credits" }
        let text = b.amount.formatted(.currency(code: c).precision(.fractionLength(short && abs(b.amount) >= 100 ? 0 : 2)).locale(locale))
        return short ? text.replacingOccurrences(of: "US$", with: "$") : text
    }
    static func balance(_ all: [Balance], short: Bool = false) -> String { all.map { balance($0, short: short) }.joined(separator: " + ") }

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
        return s < 60 ? "just now" : remaining(until: now, from: date.addingTimeInterval(59)) + " ago"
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
        case .claudeCode: "Claude Code on this Mac"
        case .claudePlan: "Claude plan limits"
        case .claudeAdmin: "Anthropic API"
        case .chatGPT: "Codex limits"
        case .openAIAdmin: "OpenAI API"
        case .gemini: "Gemini quota"
        case .geminiAPI: "Gemini API"
        case .elevenLabs: "ElevenLabs credits"
        case .openRouter: "OpenRouter balance"
        case .deepSeek: "DeepSeek balance"
        case .kimi: "Kimi balance"
        case .deepL: "DeepL characters"
        case .runway: "Runway credits"
        }
    }
}

extension UsageSource {
    var provider: Provider {
        switch self { case .claudeCode, .claudePlan, .claudeAdmin: .claude; case .chatGPT, .openAIAdmin: .chatGPT; case .gemini, .geminiAPI: .gemini; case .elevenLabs: .elevenLabs
        case .openRouter: .openRouter; case .deepSeek: .deepSeek; case .kimi: .kimi; case .deepL: .deepL; case .runway: .runway }
    }
}

extension Provider {
    var title: String { switch self { case .claude: "Claude"; case .chatGPT: "ChatGPT"; case .gemini: "Gemini"; case .elevenLabs: "ElevenLabs"
        case .openRouter: "OpenRouter"; case .deepSeek: "DeepSeek"; case .kimi: "Kimi"; case .deepL: "DeepL"; case .runway: "Runway" } }
    /// Neutral symbols: the services' logos are their own.
    var symbol: String { switch self { case .claude: "asterisk"; case .chatGPT: "circle.hexagongrid"; case .gemini: "sparkle"; case .elevenLabs: "waveform"
        case .openRouter: "arrow.triangle.branch"; case .deepSeek: "water.waves"; case .kimi: "moon"; case .deepL: "character.bubble"; case .runway: "film" } }
    var tint: Color {
        switch self {
        case .claude: Theme.violet
        case .chatGPT: Color(light: 0x0B8468, dark: 0x2FBF9A)
        case .gemini: Theme.blue
        // Only DeepL draws a bar. The others have a balance.
        case .deepL: Color(light: 0x1F6F8B, dark: 0x5BB6D6)
        default: Color(light: 0x5A5A66, dark: 0xC9C9D4)
        }
    }
    var headline: String { switch self { case .claude: "Your Claude account"; case .chatGPT: "Codex limits"; case .gemini: "Antigravity quota"; case .elevenLabs: "Plan credits"; case .deepL: "API characters"; case .runway: "API credits"
        case .openRouter, .deepSeek, .kimi: "API balance" } }
    var scope: String {
        switch self {
        case .claude: "Account limits, across every device"
        case .chatGPT: "From your ChatGPT plan"
        case .gemini: "From your Google account"
        default: "From your \(title) account"
        }
    }
}

extension Period {
    var short: String { switch self { case .day: "24 h"; case .week: "7 d"; case .month: "30 d"; case .quarter: "90 d" } }
    var long: String {
        switch self { case .day: "Last 24 hours"; case .week: "Last 7 days"; case .month: "Last 30 days"; case .quarter: "Last 90 days" }
    }
}

extension LimitReading {
    /// Session, week, then the rest by name.
    var order: String { switch window { case .session: "0"; case .weekly: "1"; case .weeklyScoped(let s): "2\(s ?? "")"; case .other(let n): "3\(n)" } }
    var title: String {
        switch window {
        case .session: "Session"
        case .weekly: "Week"
        case .weeklyScoped(let scope): scope.map { "Week · \($0)" } ?? "Week (model)"
        case .other(let name): name
        }
    }
}
