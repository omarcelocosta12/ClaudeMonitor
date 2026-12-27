import Charts
import MonitorCore
import SwiftUI

enum UsageMetric: String, CaseIterable, Identifiable {
    case tokens, cost
    var id: String { rawValue }
    var title: String { self == .tokens ? "New tokens" : "Estimated cost" }
}

struct UsageBar: Identifiable, Equatable {
    var id: String
    var title: String
    var tick: String
    /// Cache reads are kept apart: see `TokenCounts.new`.
    var tokens: Int
    var cacheReads: Int
    var cost: Double

    static func make(_ s: DashboardSnapshot, period: Period, sources: Set<UsageSource>) -> [UsageBar] {
        if period == .day {
            let cal = Calendar.current
            guard let current = cal.dateInterval(of: .hour, for: s.generatedAt)?.start else { return [] }
            let byHour = Dictionary(grouping: s.hourly.filter { sources.contains($0.source) }, by: \.hour)
            return (0..<24).reversed().map { back in
                let h = current.addingTimeInterval(Double(-back) * 3600), rows = byHour[h] ?? []
                return UsageBar(id: ISO8601.string(h), title: "\(Format.hour(h)) – \(Format.hour(h.addingTimeInterval(3600)))",
                                tick: Format.hour(h), tokens: rows.reduce(0) { $0 + $1.tokens.new },
                                cacheReads: rows.reduce(0) { $0 + $1.tokens.cacheRead },
                                cost: rows.reduce(0) { $0 + $1.estimatedCost })
            }
        }
        let days = Days.last(period.days, endingAt: s.generatedAt)
        let byDay = Dictionary(grouping: s.rows(sources, days: Set(days)), by: \.day)
        return days.map { d in
            let rows = byDay[d] ?? [], date = Days.date(d) ?? .now
            let tick = period == .week
                ? String(date.formatted(.dateTime.weekday(.abbreviated).locale(Format.locale)).prefix(3))
                : date.formatted(.dateTime.day().month(.abbreviated).locale(Format.locale))
            return UsageBar(id: d, title: Format.day(d), tick: tick, tokens: rows.reduce(0) { $0 + $1.tokens.new },
                            cacheReads: rows.reduce(0) { $0 + $1.tokens.cacheRead },
                            cost: rows.reduce(0) { $0 + $1.estimatedCost })
        }
    }
}

/// Column chart of one measure over time. Hovering a column shows its exact values.
struct UsageChart: View {
    var bars: [UsageBar]
    var metric: UsageMetric = .tokens
    var tint: Color
    var height: CGFloat = 96
    @ViewState private var hovered: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.estimateMoney) private var money

    private func value(_ b: UsageBar) -> Double { metric == .tokens ? Double(b.tokens) : money.value(b.cost) }
    private func label(_ v: Double) -> String { metric == .tokens ? Format.tokens(Int(v)) : money.label(v) }
    private var ticks: [String] {
        let step = bars.count <= 7 ? 1 : bars.count <= 24 ? 6 : bars.count <= 31 ? 7 : 21
        return bars.enumerated().filter { (bars.count - 1 - $0.offset) % step == 0 }.map(\.element.id)
    }

    var body: some View {
        let peak = bars.map(value).max() ?? 0
        Chart(bars) { b in
            BarMark(x: .value("Period", b.id), y: .value(metric.title, value(b)), width: bars.count <= 7 ? .fixed(20) : .ratio(0.68))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: bars.count > 40 ? 2 : 4, topTrailingRadius: bars.count > 40 ? 2 : 4))
                .foregroundStyle(tint.opacity(hovered == nil || hovered == b.id ? 1 : 0.42))
                .accessibilityLabel(b.title)
                .accessibilityValue(label(value(b)))
        }
        .chartXScale(domain: bars.map(\.id))
        .chartYScale(domain: 0...max(peak * 1.08, metric == .tokens ? 1 : 0.01))
        .chartXAxis {
            AxisMarks(values: ticks) { v in
                AxisValueLabel(collisionResolution: .greedy) {
                    if let id = v.as(String.self), let b = bars.first(where: { $0.id == id }) {
                        Text(b.tick).font(.system(size: 10)).foregroundStyle(Theme.tertiary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.grid)
                AxisValueLabel {
                    if let n = v.as(Double.self), n > 0 { Text(label(n)).font(.system(size: 10)).monospacedDigit().foregroundStyle(Theme.tertiary) }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { g in
                let plot = proxy.plotFrame.map { g[$0] } ?? .zero
                Color.clear.contentShape(.rect)
                    .onContinuousHover { phase in
                        if case .active(let p) = phase, plot.contains(p), !bars.isEmpty {
                            let i = Int((p.x - plot.minX) / plot.width * CGFloat(bars.count))
                            hovered = bars[min(bars.count - 1, max(0, i))].id
                        } else { hovered = nil }
                    }
                if let b = bars.first(where: { $0.id == hovered }), let x = proxy.position(forX: b.id) {
                    ChartTooltip(title: b.title, rows: [("New tokens", Format.full(b.tokens)), ("Cache reads", Format.full(b.cacheReads)), ("Estimated cost", money.text(b.cost))])
                        .fixedSize()
                        .modifier(TooltipPlacement(x: plot.minX + x, width: g.size.width))
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: bars)
        .animation(.easeOut(duration: 0.1), value: hovered)
    }
}

struct ChartTooltip: View {
    var title: String
    var rows: [(String, String)]
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.text)
            ForEach(rows, id: \.0) { r in
                HStack(spacing: 14) {
                    Text(r.0).foregroundStyle(Theme.secondary)
                    Spacer(minLength: 0)
                    Text(r.1).foregroundStyle(Theme.text).monospacedDigit()
                }
                .font(.system(size: 10.5))
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(Color(light: 0xFFFFFF, dark: 0x2B2B33), in: .rect(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline))
        .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
    }
}

/// Centers the tooltip on the column and keeps it inside the chart.
private struct TooltipPlacement: ViewModifier {
    var x: CGFloat
    var width: CGFloat
    @ViewState private var size = CGSize.zero
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .offset(x: min(max(0, x - size.width / 2), max(0, width - size.width)), y: -4)
    }
}
