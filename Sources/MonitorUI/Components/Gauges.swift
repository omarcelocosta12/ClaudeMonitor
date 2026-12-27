import MonitorCore
import SwiftUI

/// Circular limit gauge. With no value it draws a dashed track, never a zero.
struct RingGauge: View {
    var percent: Double?
    var title: String
    var caption: String
    var tint: Color
    var severity: Severity = .normal
    var size: CGFloat = 92
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var color: Color { severity.tint(tint) }
    private var line: CGFloat { size * 0.088 }

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            ZStack {
                if let percent {
                    Circle().stroke(color.opacity(0.16), lineWidth: line)
                    Circle().trim(from: 0, to: min(1, max(0.004, percent / 100)))
                        .stroke(AngularGradient(colors: [color.opacity(0.62), color], center: .center,
                                                startAngle: .zero, endAngle: .degrees(360 * min(1, max(0.05, percent / 100)))),
                                style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: percent)
                    Text(Format.percent(percent))
                        .font(.system(size: size * 0.24, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .contentTransition(.numericText(value: percent))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: percent)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(line * 1.6)
                } else {
                    Circle().stroke(Theme.hairline, style: StrokeStyle(lineWidth: line, dash: [2, 5]))
                    Image(systemName: "minus").font(.system(size: size * 0.18, weight: .medium)).foregroundStyle(Theme.tertiary)
                }
            }
            .padding(line / 2)
            .frame(width: size, height: size)

            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    if let symbol = severity.symbol { Image(systemName: symbol).foregroundStyle(color).font(.system(size: 10)) }
                    Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text)
                }
                Text(caption).font(.caption11).foregroundStyle(Theme.secondary).monospacedDigit()
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([percent.map { "\(Format.percent($0)) used" } ?? "no data", severity.label, caption].compactMap { $0 }.joined(separator: ", "))
    }
}

struct MeterBar: View {
    var percent: Double
    var tint: Color
    var height: CGFloat = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Theme.track)
                .overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: percent <= 0 ? 0 : max(height, g.size.width * min(1, percent / 100)))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: percent)
                }
        }
        .frame(height: height)
    }
}

/// One limit on one line: name, reset, percentage and bar.
struct LimitRow: View {
    var limit: LimitReading
    var tint: Color
    var severity: Severity
    var now: Date
    /// Drops the words before the countdown when two rows share a line.
    var compact = false
    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                if let s = severity.symbol { Image(systemName: s).font(.system(size: 10)).foregroundStyle(severity.tint(tint)) }
                Text(limit.title).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                if let r = limit.resetsAt { Text((compact ? "" : "resets in ") + Format.remaining(until: r, from: now)).foregroundStyle(Theme.secondary).help("Resets \(Format.dateTime(r))") }
                Text(Format.percent(limit.percent)).foregroundStyle(Theme.text).fontWeight(.medium).frame(minWidth: compact ? 0 : 34, alignment: .trailing)
            }
            .font(.caption11).monospacedDigit().lineLimit(1)
            MeterBar(percent: limit.percent, tint: severity.tint(tint))
        }
        .accessibilityElement(children: .combine)
    }
}

/// Label, value and an optional note. The note is where provenance goes.
struct Figure: View {
    var label: String
    var value: String?
    var note: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption11).foregroundStyle(Theme.secondary)
            Text(value ?? "No data")
                .font(value == nil ? .system(size: 13, weight: .medium) : .figure)
                .foregroundStyle(value == nil ? Theme.tertiary : Theme.text)
                .frame(height: 21)
                .contentTransition(.numericText())
            if let note { Text(note).font(.system(size: 10.5)).foregroundStyle(Theme.tertiary) }
        }
        .lineLimit(1).minimumScaleFactor(0.85)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct StatusLine: View {
    var state: ConnectionState
    var lastSuccess: Date?
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: state.symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(state.tint)
            Text(state.label).font(.caption11).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

extension ConnectionState {
    var isFailure: Bool { if case .failed = self { true } else { false } }
    var label: String {
        switch self {
        case .notConfigured: "Not connected"
        case .noData(let why): why
        case .connected: "Connected"
        case .failed(let why): why
        }
    }
    var symbol: String {
        switch self {
        case .notConfigured: "circle.dashed"
        case .noData: "circle"
        case .connected: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .notConfigured, .noData: Theme.tertiary
        case .connected: Theme.good
        case .failed: Theme.critical
        }
    }
}

extension DashboardSnapshot {
    /// The state worth showing for all sources together: a failure first, then a connection.
    var overallState: ConnectionState {
        let states = UsageSource.allCases.map { status($0).state }
        return states.first { if case .failed = $0 { true } else { false } }
            ?? states.first { $0 == .connected }
            ?? states.first { if case .noData = $0 { true } else { false } }
            ?? .notConfigured
    }
}
