import Charts
import MonitorCore
import SwiftUI

struct UsagePage: View {
    var snapshot: DashboardSnapshot
    var settings: AppSettings
    var period: Period
    @ViewState private var chosen: UsageSource?
    @ViewState private var metric: UsageMetric = .tokens

    var body: some View {
        let withData = [UsageSource.claudeCode, .claudeAdmin].filter(snapshot.hasData)
        let source = chosen ?? withData.first ?? .claudeCode
        VStack(spacing: Theme.Space.l) {
            SourceStrip(sources: [.claudeCode, .claudePlan, .claudeAdmin], snapshot: snapshot)
            if !snapshot.currentLimits(of: .claude).isEmpty { LimitsCard(snapshot: snapshot, settings: settings) }
            Card(padding: Theme.Space.l) {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Usage").font(.cardTitle)
                            Text("\(source.title) · \(period.long.lowercased())").font(.caption11).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        if withData.count > 1 {
                            Picker("Source", selection: Binding(get: { source }, set: { chosen = $0 })) {
                                ForEach(withData, id: \.self) { Text($0.scope == .device ? "This Mac" : "API").tag($0) }
                            }
                            .pickerStyle(.segmented).fixedSize().labelsHidden()
                        }
                        // Only Claude Code has a price table, so only it can switch to cost.
                        if source == .claudeCode {
                            Picker("Measure", selection: $metric) { ForEach(UsageMetric.allCases) { Text($0.title).tag($0) } }
                                .pickerStyle(.segmented).fixedSize().labelsHidden()
                        }
                    }
                    let bars = UsageBar.make(snapshot, period: period, sources: [source])
                    if period == .day, source.scope == .api {
                        empty("This API only reports daily totals. Choose a longer period.")
                    } else if bars.allSatisfy({ $0.tokens == 0 }) {
                        empty(snapshot.hasData(source) ? "No activity in this period." : snapshot.status(source).state == .connected ? "Connected, no usage recorded." : snapshot.status(source).state.label)
                    } else {
                        UsageChart(bars: bars, metric: source == .claudeCode ? metric : .tokens, tint: Theme.violet, height: 210)
                        Composition(tokens: snapshot.totals([source], days: Days.last(period.days, endingAt: snapshot.generatedAt)).tokens, tint: Theme.violet)
                    }
                }
            }
            if snapshot.hasData(source) { ModelTable(snapshot: snapshot, source: source, period: period, title: "Models") }
            BilledCard(snapshot: snapshot, period: period)
        }
    }
    private func empty(_ text: String) -> some View {
        Text(text).font(.body12).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity, minHeight: 140)
    }
}

private struct SourceStrip: View {
    var sources: [UsageSource]
    var snapshot: DashboardSnapshot
    var body: some View {
        Card(padding: 0) {
            HStack(spacing: 0) {
                ForEach(Array(sources.enumerated()), id: \.element) { i, s in
                    if i > 0 { Rectangle().fill(Theme.hairline).frame(width: 1, height: 36) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        StatusLine(state: snapshot.status(s).state)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.Space.l).padding(.vertical, 11)
                    .help(snapshot.status(s).state.label)
                }
            }
        }
    }
}

private struct LimitsCard: View {
    var snapshot: DashboardSnapshot
    var settings: AppSettings
    var body: some View {
        let limits = snapshot.currentLimits(of: .claude), tint = Theme.violet
        let history = snapshot.limitHistory.filter { $0.source == .claudePlan && ($0.window == .session || $0.window == .weekly) }
        Card(padding: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Account limits").font(.cardTitle)
                    Text("Used across every device, reported by Claude").font(.caption11).foregroundStyle(Theme.secondary)
                }
                HStack(alignment: .center, spacing: Theme.Space.xl) {
                    ForEach(limits.prefix(3)) { l in
                        RingGauge(percent: l.percent, title: l.title, caption: l.resetsAt.map { "in " + Format.remaining(until: $0, from: snapshot.generatedAt) } ?? "no reset time",
                                  tint: tint, severity: .init(percent: l.percent, warn: settings.warnPercent, critical: settings.criticalPercent), size: 96)
                    }
                    if history.count > 2 { LimitHistoryChart(history: history, tint: tint, warn: settings.warnPercent, now: snapshot.generatedAt).padding(.leading, 8) }
                    else { Text("Limit history will build up with the next readings.").font(.caption11).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity) }
                }
                ForEach(limits.dropFirst(3)) { l in
                    LimitRow(limit: l, tint: tint, severity: .init(percent: l.percent, warn: settings.warnPercent, critical: settings.criticalPercent), now: snapshot.generatedAt)
                }
            }
        }
    }
}

private struct LimitHistoryChart: View {
    var history: [LimitReading]
    var tint: Color
    var warn: Double
    var now: Date
    @ViewState private var hovered: Date?

    private struct Point: Identifiable { var id: Int; var at: Date; var percent: Double; var name: String; var run: String }
    /// Breaks the line where the app was not collecting, instead of drawing across the gap.
    private var points: [Point] {
        var last: [String: (Date, Int)] = [:]
        return history.enumerated().map { i, l in
            let name = l.title, run = last[name].map { l.capturedAt.timeIntervalSince($0.0) > 2.5 * 3600 ? $0.1 + 1 : $0.1 } ?? 0
            last[name] = (l.capturedAt, run)
            return Point(id: i, at: l.capturedAt, percent: min(100, l.percent), name: name, run: "\(name)\(run)")
        }
    }
    private func color(_ name: String) -> Color { name == "Session" ? tint : Theme.secondary }

    var body: some View {
        let points = points
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                Text("Last 7 days").foregroundStyle(Theme.secondary)
                Spacer()
                ForEach(["Session", "Week"], id: \.self) { n in
                    HStack(spacing: 5) { Capsule().fill(color(n)).frame(width: 12, height: 3); Text(n).foregroundStyle(Theme.secondary) }
                }
            }
            .font(.caption11)
            Chart {
                RuleMark(y: .value("Alert", warn)).lineStyle(.init(lineWidth: 1.5, dash: [6, 4])).foregroundStyle(Theme.tertiary)
                    .annotation(position: .top, alignment: .leading, spacing: 1) { Text("Alert at \(Format.percent(warn))").font(.system(size: 9.5)).foregroundStyle(Theme.tertiary) }
                ForEach(points) { p in
                    LineMark(x: .value("Time", p.at), y: .value("Used", p.percent), series: .value("Series", p.run))
                        .foregroundStyle(color(p.name)).lineStyle(.init(lineWidth: 2, lineCap: .round, lineJoin: .round)).interpolationMethod(.stepEnd)
                        .accessibilityLabel(p.name).accessibilityValue(Format.percent(p.percent))
                }
                if let hovered { RuleMark(x: .value("Time", hovered)).lineStyle(.init(lineWidth: 1)).foregroundStyle(Theme.hairline) }
            }
            .chartYScale(domain: 0...100)
            .chartXScale(domain: now.addingTimeInterval(-7 * 86400)...now)
            .chartXAxis { AxisMarks(values: .stride(by: .day)) { v in
                AxisValueLabel { if let d = v.as(Date.self) { Text(String(d.formatted(.dateTime.weekday(.abbreviated).locale(Format.locale)).prefix(3))).font(.system(size: 10)).foregroundStyle(Theme.tertiary) } }
            } }
            .chartYAxis { AxisMarks(position: .trailing, values: [0, 50, 100]) { v in
                AxisGridLine(stroke: .init(lineWidth: 1)).foregroundStyle(Theme.grid)
                AxisValueLabel { if let n = v.as(Double.self) { Text(Format.percent(n)).font(.system(size: 10)).foregroundStyle(Theme.tertiary) } }
            } }
            .chartOverlay { proxy in
                GeometryReader { g in
                    let plot = proxy.plotFrame.map { g[$0] } ?? .zero
                    Color.clear.contentShape(.rect).onContinuousHover { phase in
                        if case .active(let p) = phase, plot.contains(p), let at: Date = proxy.value(atX: p.x - plot.minX) {
                            hovered = points.min { abs($0.at.timeIntervalSince(at)) < abs($1.at.timeIntervalSince(at)) }?.at
                        } else { hovered = nil }
                    }
                    if let hovered, let x = proxy.position(forX: hovered) {
                        ChartTooltip(title: Format.dateTime(hovered), rows: ["Session", "Week"].compactMap { n in points.last { $0.name == n && $0.at <= hovered }.map { (n, Format.percent($0.percent)) } })
                            .fixedSize().offset(x: min(max(0, plot.minX + x - 60), max(0, g.size.width - 130))).allowsHitTesting(false)
                    }
                }
            }
            .frame(height: 120)
        }
        .frame(maxWidth: .infinity)
    }
}

/// What the token total is made of. Cache reads dominate and cost the least, so the split matters.
private struct Composition: View {
    var tokens: TokenCounts
    var tint: Color

    private struct Part: Identifiable { var id: String; var count: Int; var opacity: Double }
    private var parts: [Part] {
        [Part(id: "Cache read", count: tokens.cacheRead, opacity: 0.38), Part(id: "Cache write", count: tokens.cacheWrite, opacity: 0.62),
         Part(id: "Input", count: tokens.input, opacity: 0.8), Part(id: "Output", count: tokens.output, opacity: 1)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { g in bar(width: g.size.width) }
                .frame(height: 8).clipShape(.capsule).accessibilityHidden(true)
            HStack(spacing: 18) { ForEach(parts.filter { $0.count > 0 }) { legend($0) } }
                .font(.caption11).lineLimit(1)
        }
    }

    private func bar(width: CGFloat) -> some View {
        let shown = parts.filter { $0.count > 0 }
        let space = width - CGFloat(max(0, shown.count - 1)) * 2
        let total = CGFloat(max(1, tokens.total))
        return HStack(spacing: 2) {
            ForEach(shown) { p in
                Rectangle().fill(tint.opacity(p.opacity)).frame(width: max(2, space * CGFloat(p.count) / total))
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private func legend(_ p: Part) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(tint.opacity(p.opacity)).frame(width: 8, height: 8)
            Text(p.id).foregroundStyle(Theme.secondary)
            Text(Format.tokens(p.count)).fontWeight(.medium).monospacedDigit()
        }
        .help("\(Format.full(p.count)) tokens")
        .accessibilityElement(children: .combine)
    }
}

struct ModelTable: View {
    var snapshot: DashboardSnapshot
    var source: UsageSource
    var period: Period
    var title: String
    @Environment(\.estimateMoney) private var money

    private struct Entry { var model: String; var tokens = TokenCounts(); var requests = 0; var cost: Double? }
    private var rows: [Entry] {
        let days = Set(Days.last(period.days, endingAt: snapshot.generatedAt))
        var byModel: [String: Entry] = [:]
        for r in snapshot.rows([source], days: days) {
            var e = byModel[r.model] ?? Entry(model: r.model)
            e.tokens = e.tokens + r.tokens
            e.requests += r.requests
            if r.unpricedRecords < r.records { e.cost = (e.cost ?? 0) + r.estimatedCost }
            byModel[r.model] = e
        }
        return byModel.values.sorted { $0.tokens.total > $1.tokens.total }
    }

    var body: some View {
        let rows = rows
        let priced = source == .claudeCode
        Card(padding: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.cardTitle)
                    Spacer()
                    Text(period == .day ? "Today" : period.long).font(.caption11).foregroundStyle(Theme.secondary)
                }
                if rows.isEmpty { Text("No activity in this period.").font(.body12).foregroundStyle(Theme.tertiary) } else {
                    Grid(alignment: .trailing, horizontalSpacing: 20, verticalSpacing: 9) {
                        GridRow {
                            Text("Model").gridColumnAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            Text("Responses"); Text("Input"); Text("Cache write"); Text("Cache read"); Text("Output")
                            if priced { Text("Estimated") }
                        }
                        .font(.caption11).foregroundStyle(Theme.secondary)
                        Hairline().gridCellColumns(priced ? 7 : 6)
                        ForEach(rows, id: \.model) { r in
                            GridRow {
                                Text(Format.model(r.model)).fontWeight(.medium).help(r.model).frame(maxWidth: .infinity, alignment: .leading)
                                // The Anthropic API reports tokens without a request count.
                                Text(r.requests == 0 ? "n/a" : Format.full(r.requests))
                                Text(Format.tokens(r.tokens.input)); Text(Format.tokens(r.tokens.cacheWrite)); Text(Format.tokens(r.tokens.cacheRead)); Text(Format.tokens(r.tokens.output))
                                if priced { Text(r.cost.map { money.text($0) } ?? "no price").fontWeight(.medium) }
                            }
                        }
                    }
                    .font(.body12).monospacedDigit().lineLimit(1)
                }
            }
        }
    }
}

private struct BilledCard: View {
    var snapshot: DashboardSnapshot
    var period: Period
    var body: some View {
        let from = Days.last(period.days, endingAt: snapshot.generatedAt).first ?? ""
        let rows = snapshot.billed.filter { $0.day >= from && $0.source == .claudeAdmin }
        let items = Dictionary(grouping: rows) { "\($0.item)|\($0.currency)" }.values
            .map { (item: $0[0].item, currency: $0[0].currency, amount: $0.reduce(0) { $0 + $1.amount }) }.sorted { $0.amount > $1.amount }
        Card(padding: Theme.Space.l) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Billed by the API").font(.cardTitle)
                        if !rows.isEmpty { Text("Amounts reported by Anthropic, per UTC day. Today may be incomplete.").font(.caption11).foregroundStyle(Theme.secondary) }
                    }
                    Spacer()
                    if !rows.isEmpty { Text(Format.money(snapshot.billedTotals(from: from, source: .claudeAdmin))).font(.figure) }
                }
                if items.isEmpty { Text(message).font(.body12).foregroundStyle(Theme.tertiary) } else {
                    Hairline()
                    ForEach(items.prefix(8), id: \.item) { i in
                        HStack { Text(i.item).lineLimit(1); Spacer(); Text(Format.money(i.amount, i.currency)).monospacedDigit().fontWeight(.medium) }.font(.body12)
                    }
                    if items.count > 8 { Text("and \(items.count - 8) more").font(.caption11).foregroundStyle(Theme.tertiary) }
                }
            }
        }
    }
    private var message: String {
        snapshot.status(.claudeAdmin).state == .connected ? "No costs in this period." : "Add an admin key in Settings to see the billed cost."
    }
}
