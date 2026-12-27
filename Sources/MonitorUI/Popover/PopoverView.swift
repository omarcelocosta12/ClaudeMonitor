import MonitorCore
import SwiftUI

public struct PopoverView: View {
    @Environment(AppModel.self) private var model
    @ViewState private var period: Period = .week
    var openAnalytics: () -> Void
    var openSettings: () -> Void

    public init(openAnalytics: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.openAnalytics = openAnalytics
        self.openSettings = openSettings
    }

    public var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = Date.now
            VStack(spacing: 0) {
                PopoverHeader(limit: model.headline)
                Hairline()
                content(now: now).padding(Theme.Space.m)
                Hairline()
                PopoverFooter(now: now, openAnalytics: openAnalytics, openSettings: openSettings)
            }
        }
        .frame(width: Theme.popoverWidth)
        .background(Backdrop())
        .foregroundStyle(Theme.text)
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if let error = model.fatalError {
            Notice(symbol: "externaldrive.badge.exclamationmark", title: "Your data could not be opened", message: error,
                   action: ("Try Again", model.refresh))
        } else if !model.hasLoaded {
            FirstLoad()
        } else {
            VStack(spacing: 10) {
                ClaudeCard(snapshot: model.snapshot, settings: model.settings, now: now, openSettings: openSettings)
                HistoryCard(snapshot: model.snapshot, period: $period)
                BilledStrip(snapshot: model.snapshot)
            }
        }
    }
}

private struct PopoverHeader: View {
    /// The same limit as the menu bar, so its "left" is explained next to the rings, which show what is used.
    var limit: LimitReading?
    var body: some View {
        HStack(spacing: 9) {
            AppMark(size: 24)
            Text("ClaudeMonitor").font(.system(size: 14, weight: .semibold))
            Spacer()
            if let limit {
                HStack(spacing: 4) {
                    Text("\(Format.percent(limit.remainingPercent)) left").fontWeight(.semibold)
                    Text(limit.window == .session ? "this session" : "this week").foregroundStyle(Theme.secondary)
                }
                .font(.body12).monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 14).frame(height: 48)
    }
}

private struct ClaudeCard: View {
    var snapshot: DashboardSnapshot
    var settings: AppSettings
    var now: Date
    var openSettings: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let limits = snapshot.currentLimits
        let session = limits.first { $0.window == .session }, week = limits.first { $0.window == .weekly }
        let others = limits.filter { $0.window != .session && $0.window != .weekly }
        // A single model-specific limit joins the rings; more than one becomes a list.
        let third = others.count == 1 ? others.first : nil
        let size: CGFloat = third == nil ? 84 : 76
        let plan = snapshot.status(.claudePlan)
        Card {
            VStack(spacing: Theme.Space.m) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Your Claude account").font(.cardTitle)
                        if !limits.isEmpty { Text("Used across every device, reported by Claude").font(.caption11).foregroundStyle(Theme.secondary) }
                    }
                    Spacer()
                    // A failure is explained under the rings.
                    if !plan.state.isFailure { StatusLine(state: plan.state) }
                }
                if limits.isEmpty {
                    PlanPrompt(state: plan.state, isBusy: model.isRefreshing) {
                        settings.claudePlanEnabled = true
                        model.refresh()
                    }
                } else {
                    HStack(spacing: 0) {
                        ring(session, title: "Session", size: size).frame(maxWidth: .infinity)
                        ring(week, title: "Week", size: size).frame(maxWidth: .infinity)
                        if let third { ring(third, title: third.title, size: size).frame(maxWidth: .infinity) }
                    }
                    ForEach(third == nil ? others : []) { l in LimitRow(limit: l, tint: Theme.violet, severity: severity(l), now: now) }
                    if case .failed(let why) = plan.state {
                        Label("\(why) Values from \(Format.ago(limits.map(\.capturedAt).max() ?? now, from: now)).", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption11).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func severity(_ l: LimitReading) -> Severity { .init(percent: l.percent, warn: settings.warnPercent, critical: settings.criticalPercent) }

    private func ring(_ l: LimitReading?, title: String, size: CGFloat) -> some View {
        RingGauge(percent: l?.percent, title: title,
                  caption: l?.resetsAt.map { (size < 80 ? "in " : "resets in ") + "\(Format.remaining(until: $0, from: now))" } ?? (l == nil ? "not reported" : "no reset time"),
                  tint: Theme.violet, severity: l.map(severity) ?? .normal, size: size)
        .help(l?.resetsAt.map { "Resets \(Format.dateTime($0))" } ?? "")
    }
}

/// Shown instead of the rings until plan limits are available.
private struct PlanPrompt: View {
    var state: ConnectionState
    var isBusy: Bool
    var enable: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            ZStack {
                Circle().stroke(Theme.violet.opacity(0.18), lineWidth: 5)
                Circle().trim(from: 0, to: 0.3).stroke(Theme.violet, style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    .opacity(state == .notConfigured ? 1 : 0.4)
            }
            .frame(width: 44, height: 44).padding(2.5)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(message).font(.caption11).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(state == .notConfigured ? "Turn On" : "Try Again", action: enable)
                .buttonStyle(PillButtonStyle(prominent: state == .notConfigured)).disabled(isBusy)
        }
    }
    private var title: String { state == .notConfigured ? "Session and weekly limits" : "Limits unavailable" }
    private var message: String {
        switch state {
        case .notConfigured: "Asks the installed Claude Code. Uses no tokens."
        case .noData(let m), .failed(let m): m
        case .connected: "The last period ended. Refresh to see the new one."
        }
    }
}

private struct HistoryCard: View {
    var snapshot: DashboardSnapshot
    @Binding var period: Period
    var body: some View {
        let bars = UsageBar.make(snapshot, period: period, sources: [.claudeCode])
        let total = bars.reduce(0) { $0 + $1.tokens }
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Claude Code on this Mac").font(.cardTitle)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(Format.tokens(total)).font(.figure).contentTransition(.numericText(value: Double(total)))
                            Text("new tokens").font(.caption11).foregroundStyle(Theme.secondary)
                        }
                    }
                    Spacer()
                    PeriodPicker(selection: $period)
                }
                if total == 0 {
                    Text(snapshot.status(.claudeCode).state == .connected ? "No activity in this period." : snapshot.status(.claudeCode).state.label)
                        .font(.caption11).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity, minHeight: 80)
                } else {
                    UsageChart(bars: bars, tint: Theme.violet, height: 80)
                }
                Hairline()
                let today = snapshot.totals([.claudeCode], days: Days.last(1, endingAt: snapshot.generatedAt))
                let context = snapshot.contexts.first { $0.source == .claudeCode }
                HStack(alignment: .top) {
                    Figure(label: "New tokens today", value: today.records > 0 ? Format.tokens(today.tokens.new) : nil)
                        .help("Input, output and cache writes. Not counted: \(Format.tokens(today.tokens.cacheRead)) cache reads, the conversation being read again with each response.")
                    Figure(label: "Responses today", value: today.records > 0 ? Format.full(today.requests) : nil)
                    Figure(label: "Context in use", value: context.map { Format.tokens($0.tokens) })
                        .help("Input tokens of the latest Claude Code response. The transcripts do not include the window size, so there is no percentage.")
                }
            }
        }
        .zIndex(1)
    }
}

/// The bill reported by Anthropic, shown only when there is one. Estimates stay in the analytics window.
private struct BilledStrip: View {
    var snapshot: DashboardSnapshot
    var body: some View {
        let billed = snapshot.billedTotals(from: String(Days.key(snapshot.generatedAt).prefix(8)) + "01")
        if !billed.isEmpty {
            Card {
                HStack(alignment: .firstTextBaseline) {
                    Text("API billed this month").font(.cardTitle)
                    Spacer()
                    Text(Format.money(billed)).font(.figure).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .help("Cost reported by the Anthropic Admin API. Does not include subscriptions.")
            }
        }
    }
}

private struct PopoverFooter: View {
    @Environment(AppModel.self) private var model
    var now: Date
    var openAnalytics: () -> Void
    var openSettings: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            Button(action: model.refresh) {
                if model.isRefreshing { ProgressView().controlSize(.small).scaleEffect(0.8) } else { Image(systemName: "arrow.clockwise") }
            }
            .buttonStyle(IconButtonStyle()).disabled(model.isRefreshing)
            .keyboardShortcut("r").help("Refresh now (⌘R)").accessibilityLabel("Refresh now")
            Text(model.isRefreshing ? "Refreshing…" : lastUpdate).font(.caption11).foregroundStyle(Theme.secondary).monospacedDigit().padding(.leading, 2)
            Spacer()
            Button(action: openAnalytics) { Label("Analytics", systemImage: "chart.bar.xaxis") }
                .buttonStyle(PillButtonStyle()).help("Open full analytics")
            Button(action: openSettings) { Image(systemName: "gearshape") }
                .buttonStyle(IconButtonStyle()).keyboardShortcut(",").help("Settings (⌘,)").accessibilityLabel("Settings")
            Button { NSApplication.shared.terminate(nil) } label: { Image(systemName: "power") }
                .buttonStyle(IconButtonStyle()).keyboardShortcut("q").help("Quit (⌘Q)").accessibilityLabel("Quit ClaudeMonitor")
        }
        .padding(.horizontal, 8).frame(height: 44)
    }

    private var lastUpdate: String {
        guard let d = model.snapshot.statuses.values.compactMap(\.lastSuccess).max() else { return "No data yet" }
        return "Updated \(Format.ago(d, from: now))"
    }
}

struct Notice: View {
    var symbol: String
    var title: String
    var message: String
    var action: (String, () -> Void)?
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26, weight: .light)).foregroundStyle(Theme.secondary)
            Text(title).font(.cardTitle)
            Text(message).font(.body12).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let action { Button(action.0, action: action.1).buttonStyle(PillButtonStyle(prominent: true)).padding(.top, 4) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 36).padding(.horizontal, 20)
    }
}

/// First run: reading months of transcripts takes a few seconds.
private struct FirstLoad: View {
    var body: some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.regular)
            Text("Reading the history on this Mac").font(.cardTitle)
            Text("This only happens once. After that, the app reads only what changed.").font(.body12).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 60).padding(.horizontal, 24)
    }
}
