import MonitorCore
import SwiftUI

/// Laid out like a macOS menu: a tab per service, plain sections between separators, then commands.
public struct PopoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewState private var period: Period = .week
    @ViewState private var contentHeight: CGFloat = 0
    /// Room under the menu bar. Nil asks the screen.
    var room: CGFloat?
    var openAnalytics: () -> Void
    var openSettings: () -> Void

    public init(room: CGFloat? = nil, openAnalytics: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.room = room
        self.openAnalytics = openAnalytics
        self.openSettings = openSettings
    }

    public var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = Date.now
            VStack(spacing: 0) {
                if model.fatalError == nil, model.hasLoaded, model.providers.count > 1 {
                    ProviderTabs(providers: model.providers, selection: model.provider, snapshot: model.snapshot, settings: model.settings) { model.settings.provider = $0 }
                    Separator()
                }
                fitted(now: now)
                Separator()
                Commands(openAnalytics: openAnalytics, openSettings: openSettings)
            }
        }
        .frame(width: Theme.popoverWidth)
        .environment(\.estimateMoney, model.estimateMoney)
        // The window brings the system's menu material. This only steadies the contrast over busy wallpapers.
        .background(Theme.window.opacity(reduceTransparency ? 1 : 0.26).ignoresSafeArea())
        .foregroundStyle(Theme.text)
    }

    /// On a short screen the middle scrolls, so the tabs and the commands never leave it.
    @ViewBuilder private func fitted(now: Date) -> some View {
        let tabs: CGFloat = model.providers.count > 5 ? 116 : model.providers.count > 1 ? 66 : 0, commands: CGFloat = 170
        let limit = max(240, (room ?? NSScreen.main?.visibleFrame.height ?? 900) - tabs - commands - 12)
        let measured = content(now: now).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        if contentHeight > limit { ScrollView { measured }.frame(height: limit) } else { measured }
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if let error = model.fatalError {
            Notice(symbol: "externaldrive.badge.exclamationmark", title: "Your data could not be opened", message: error,
                   action: ("Try Again", model.refresh))
        } else if !model.hasLoaded {
            FirstLoad()
        } else {
            let provider = model.provider
            VStack(spacing: 0) {
                ServiceHeader(provider: provider, hasPlan: model.hasPlan(provider), snapshot: model.snapshot, isRefreshing: model.isRefreshing, now: now).inset()
                if model.hasPlan(provider), !provider.isPrepaid || needsNote(provider) {
                    Separator()
                    Limits(provider: provider, snapshot: model.snapshot, settings: model.settings, now: now, openSettings: openSettings).inset()
                }
                if provider == .claude {
                    Separator()
                    Activity(snapshot: model.snapshot, period: $period).inset().zIndex(1)
                    if !model.snapshot.daily.isEmpty {
                        Separator()
                        EstimatedValue(snapshot: model.snapshot).inset()
                    }
                }
                if let source = provider.apiLimitSource, model.hasAPILimits(provider) {
                    Separator()
                    APILimits(source: source, provider: provider, snapshot: model.snapshot, settings: model.settings, now: now, openSettings: openSettings).inset()
                }
                if let source = provider.billSource, model.hasBill(provider) {
                    Separator()
                    Bill(source: source, snapshot: model.snapshot).inset()
                }
            }
        }
    }
}

private extension PopoverView {
    /// A prepaid service fits in the header, unless there is something to explain.
    func needsNote(_ provider: Provider) -> Bool { model.snapshot.balances(of: provider).isEmpty || model.snapshot.status(provider.limitSource).state.isFailure }
}

private extension View {
    func inset() -> some View { padding(.horizontal, 16).padding(.vertical, 11) }
}

private struct Separator: View {
    var body: some View { Hairline().padding(.horizontal, 16) }
}

private struct ProviderTabs: View {
    var providers: [Provider]
    var selection: Provider
    var snapshot: DashboardSnapshot
    var settings: AppSettings
    var select: (Provider) -> Void

    var body: some View {
        // Up to five fit in a row. More are split evenly over two.
        let perRow = providers.count > 5 ? (providers.count + 1) / 2 : providers.count
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: perRow), spacing: 4) {
            ForEach(providers) { p in
                Tab(provider: p, limit: snapshot.tightestLimit(of: p), balance: snapshot.balances(of: p), settings: settings, isSelected: p == selection) { select(p) }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
    }

    private struct Tab: View {
        var provider: Provider
        var limit: LimitReading?
        var balance: [Balance]
        var settings: AppSettings
        var isSelected: Bool
        var action: () -> Void
        @ViewState private var hovering = false

        var body: some View {
            Button(action: action) {
                VStack(spacing: 3) {
                    Image(systemName: provider.symbol).font(.system(size: 14, weight: .medium)).frame(height: 17)
                    Text(provider.title).font(.system(size: 11, weight: isSelected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 4)
                    // The bar of the selected service is right below, in full size.
                    MeterBar(percent: limit?.percent ?? 0, tint: tint, height: 3).opacity(isSelected || provider.isPrepaid ? 0 : 1).padding(.horizontal, 8)
                }
                .foregroundStyle(isSelected ? .white : Theme.secondary)
                .padding(.top, 6).padding(.bottom, 5).frame(maxWidth: .infinity)
                .background(isSelected ? Theme.selection : hovering ? Theme.control : .clear, in: .rect(cornerRadius: 7, style: .continuous))
                .contentShape(.rect(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityLabel(limit.map { "\(provider.title), \(Format.percent($0.percent)) used" } ?? (balance.isEmpty ? provider.title : "\(provider.title), \(Format.balance(balance)) left"))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        private var tint: Color {
            Severity(percent: limit?.percent ?? 0, warn: settings.warnPercent, critical: settings.criticalPercent).tint(provider.tint)
        }
    }
}

/// Says what the tab does not: the model in use, where the numbers come from, how old they are and what is left.
private struct ServiceHeader: View {
    var provider: Provider
    var hasPlan: Bool
    var snapshot: DashboardSnapshot
    var isRefreshing: Bool
    var now: Date

    var body: some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if provider == .claude, let latest = snapshot.latestModel(now: now) {
                    Text(Format.model(latest.id)).font(.menuTitle).contentTransition(.opacity)
                        .help("The model of the latest Claude Code response on this Mac.")
                    Text(latest.inUse ? "in use" : "last used \(Format.ago(latest.at, from: now))").font(.body12).foregroundStyle(Theme.secondary)
                } else {
                    Text(hasPlan ? provider.headline : provider == .gemini ? "Gemini API" : "Paid API").font(.menuTitle)
                }
                Spacer()
                let balances = snapshot.balances(of: provider)
                if !balances.isEmpty { Text("\(Format.balance(balances)) left").font(.menuTitle).monospacedDigit() }
                if let limit = snapshot.tightestLimit(of: provider) {
                    Text("\(Format.percent(limit.remainingPercent)) left").font(.menuTitle).monospacedDigit()
                    if limit.window == .session || limit.window == .weekly {
                        Text(limit.window == .session ? "this session" : "this week").font(.body12).foregroundStyle(Theme.secondary)
                    }
                }
            }
            HStack {
                Text(hasPlan ? provider.scope : provider == .gemini ? "From your Google Cloud projects" : "From your API organization")
                Spacer()
                Text(isRefreshing ? "Refreshing…" : age).monospacedDigit()
            }
            .font(.caption11).foregroundStyle(Theme.secondary)
        }
        .lineLimit(1)
    }

    /// The age of the limits, not of the last read of the transcripts, which happens far more often.
    private var age: String {
        let read = snapshot.currentLimits(of: provider).map(\.capturedAt).max() ?? snapshot.balances(of: provider).first?.capturedAt ?? snapshot.status(hasPlan ? provider.limitSource : provider.billSource ?? provider.apiLimitSource ?? provider.limitSource).lastSuccess
        return read.map { "Updated \(Format.ago($0, from: now))" } ?? (hasPlan && !provider.isPrepaid ? "No limits yet" : "Not read yet")
    }
}

private struct Limits: View {
    var provider: Provider
    var snapshot: DashboardSnapshot
    var settings: AppSettings
    var now: Date
    var openSettings: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let limits = snapshot.currentLimits(of: provider).sorted { $0.order < $1.order }
        let state = snapshot.status(provider.limitSource).state
        VStack(alignment: .leading, spacing: 13) {
            let balance = snapshot.balances(of: provider).first
            if limits.isEmpty, balance == nil { prompt(state) }
            ForEach(limits) { LimitSection(limit: $0, tint: provider.tint, severity: .init(percent: $0.percent, warn: settings.warnPercent, critical: settings.criticalPercent), now: now) }
            if let read = limits.map(\.capturedAt).max() ?? balance?.capturedAt, case .failed(let why) = state {
                HStack(spacing: Theme.Space.m) {
                    Label("\(why.hasSuffix(".") ? why : why + ".") Values from \(Format.ago(read, from: now)).", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption11).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    if state.isKeyProblem { Spacer(minLength: 0); KeyButton(state: state, source: provider.limitSource, openSettings: openSettings) }
                }
            }
        }
    }

    private func prompt(_ state: ConnectionState) -> some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 3) {
                Text(state == .notConfigured ? provider == .claude ? "Session and weekly limits" : "Connecting" : state == .connected ? "Waiting for the new period" : provider.isPrepaid ? "Balance unavailable" : "Limits unavailable").font(.cardTitle)
                Text(message(state)).font(.caption11).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if state == .notConfigured, provider == .claude {
                Button("Turn On") { Task { await model.setEnabled(.claude, true) } }.buttonStyle(PillButtonStyle(prominent: true)).disabled(model.isRefreshing)
            } else if state.isKeyProblem {
                KeyButton(state: state, source: provider.limitSource, openSettings: openSettings)
            } else {
                Button("Try Again", action: model.refresh).buttonStyle(PillButtonStyle()).disabled(model.isRefreshing)
            }
        }
    }
    private func message(_ state: ConnectionState) -> String {
        switch state {
        case .notConfigured: provider == .claude ? "Asks the installed Claude Code. Uses no tokens." : "Reading for the first time."
        case .noData(let m), .failed(let m): m
        case .connected: "The last period ended. Refresh to see the new one."
        }
    }
}

/// What solves a problem with a key: the permission of macOS, or a look at the key itself.
private struct KeyButton: View {
    var state: ConnectionState
    var source: UsageSource
    var openSettings: () -> Void
    @Environment(AppModel.self) private var model
    var body: some View {
        if state.needsKeyAccess {
            Button("Allow…") { Task { await model.allowKeyAccess(for: source) } }.buttonStyle(PillButtonStyle(prominent: true)).fixedSize()
                .help("macOS asks for your Mac password. Choose Always Allow.").accessibilityLabel("Allow the app to use this key")
        } else {
            Button("Check Key…") { model.settingsTab = .services; openSettings() }.buttonStyle(PillButtonStyle()).fixedSize()
        }
    }
}

/// Daily requests of an API: how many in all, then one row per project and model used today, because each has a limit of its own. The closest to its limit comes first.
private struct APILimits: View {
    static let most = 4
    var source: UsageSource
    var provider: Provider
    var snapshot: DashboardSnapshot
    var settings: AppSettings
    var now: Date
    var openSettings: () -> Void
    @Environment(AppModel.self) private var model
    var body: some View {
        let limits = snapshot.currentLimits.filter { $0.source == source }.sorted { ($1.percent, $0.kind) < ($0.percent, $1.kind) }
        let state = snapshot.status(source).state
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.hasPlan(provider) ? "\(source.title) requests today" : "Requests today").font(.cardTitle)
                    if let note = note(state, limits) { Text(note).font(.caption11).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                if state.isKeyProblem { KeyButton(state: state, source: source, openSettings: openSettings) }
            }
            ForEach(limits.prefix(Self.most)) { LimitSection(limit: $0, tint: provider.tint, severity: .init(percent: $0.percent, warn: settings.warnPercent, critical: settings.criticalPercent), now: now) }
            if limits.count > Self.most { Text("\(limits.count - Self.most) more, further from their limit").font(.caption11).foregroundStyle(Theme.secondary) }
        }
    }
    private func note(_ state: ConnectionState, _ limits: [LimitReading]) -> String? {
        switch state {
        case .failed(let why): why
        case .noData(let why) where limits.isEmpty: why
        case .notConfigured: "Reading for the first time."
        case .connected, .noData: limits.isEmpty ? "A new day has begun. Refresh to see it." : total(limits)
        }
    }
    private func total(_ limits: [LimitReading]) -> String {
        let projects = Set(limits.map { $0.kind.prefix { $0 != "|" } }).count
        return "\(Format.full(limits.reduce(0) { $0 + ($1.amount?.used ?? 0) })) against daily limits, in \(projects == 1 ? "1 project" : "\(projects) projects")"
    }
}

/// One limit: name, bar, share used and reset.
private struct LimitSection: View {
    var limit: LimitReading
    var tint: Color
    var severity: Severity
    var now: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(limit.title).font(.cardTitle)
            MeterBar(percent: limit.percent, tint: severity.tint(tint), height: 6)
            HStack(spacing: 4) {
                if let s = severity.symbol { Image(systemName: s).font(.system(size: 10)).foregroundStyle(severity.tint(tint)).accessibilityLabel(severity.label ?? "") }
                Text("\(Format.percent(limit.percent)) used").foregroundStyle(Theme.text)
                if let a = limit.amount { Text("\(Format.full(a.used)) of \(Format.full(a.total))").foregroundStyle(Theme.secondary) }
                Spacer()
                Text(limit.resetsAt.map { "Resets in \(Format.remaining(until: $0, from: now))" } ?? "No reset time").foregroundStyle(Theme.secondary)
                    .help(limit.resetsAt.map { "Resets \(Format.dateTime($0))" } ?? "")
            }
            .font(.body12).monospacedDigit().lineLimit(1)
            if let pace = limit.pace(at: now) {
                Text(pace == .lasts ? "At this pace, it lasts until the reset" : "At this pace, it runs out \(runsOut(pace))").font(.caption11).foregroundStyle(Theme.secondary)
                    .help("Assumes you go on using it at the average rate since the week began.")
            }
        }
        .accessibilityElement(children: .combine)
    }
    private func runsOut(_ pace: LimitReading.Pace) -> String {
        guard case .runsOut(let date) = pace, date > now else { return "very soon" }
        return "in \(Format.remaining(until: date, from: now))"
    }
}

private struct Activity: View {
    var snapshot: DashboardSnapshot
    @Binding var period: Period
    var body: some View {
        let bars = UsageBar.make(snapshot, period: period, sources: [.claudeCode])
        let total = bars.reduce(0) { $0 + $1.tokens }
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
        .zIndex(1)
    }
}

/// Claude Code tokens at list price. A comparison, so it says it is not a charge.
private struct EstimatedValue: View {
    var snapshot: DashboardSnapshot
    @Environment(\.estimateMoney) private var money
    var body: some View {
        let month = snapshot.totals([.claudeCode], days: Days.last(30, endingAt: snapshot.generatedAt))
        let today = snapshot.totals([.claudeCode], days: Days.last(1, endingAt: snapshot.generatedAt))
        VStack(alignment: .leading, spacing: 4) {
            Text("Estimated API value").font(.cardTitle)
            row("Today", today)
            row("Last 30 days", month)
            HStack {
                Text("Not a charge: a plan does not bill per token")
                Spacer()
                if let note = money.note { Text(note) }
            }
            .font(.caption11).foregroundStyle(Theme.secondary).padding(.top, 1)
        }
        .lineLimit(1)
        .help("What the Claude Code tokens on this Mac, cache reads included, cost at Anthropic's API list prices." + (month.unpricedRecords > 0 ? " Responses from models without a known price are left out." : ""))
    }
    private func row(_ title: String, _ t: DashboardSnapshot.Totals) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(t.records == 0 ? "No activity" : t.estimate.map { "≈ \(money.text($0))" } ?? "No known price").monospacedDigit().foregroundStyle(t.records == 0 ? Theme.secondary : Theme.text)
        }
        .font(.body12)
        .accessibilityElement(children: .combine)
    }
}

/// What the paid API cost this month, as the provider bills it. Separate from the plan, which has its own price.
private struct Bill: View {
    var source: UsageSource
    var snapshot: DashboardSnapshot
    var body: some View {
        // Bills are kept per UTC day.
        let today = Days.key(snapshot.generatedAt, in: Days.utc), month = String(today.prefix(8)) + "01"
        let isExtra = source == .elevenLabs
        let billed = snapshot.billedTotals(from: isExtra ? "" : month, source: source)
        let tokens = snapshot.daily.filter { $0.source == source && $0.day >= month }.reduce(0) { $0 + $1.tokens.total }
        let state = snapshot.status(source).state
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(isExtra ? "Beyond the plan" : "Paid API this month").font(.cardTitle)
                Spacer()
                if !billed.isEmpty { Text(Format.money(billed)).font(.cardTitle).monospacedDigit() }
            }
            Group {
                if case .failed(let why) = state {
                    HStack(spacing: Theme.Space.m) {
                        Label(why, systemImage: "exclamationmark.triangle.fill")
                        if state.needsKeyAccess { Spacer(minLength: 0); KeyButton(state: state, source: source, openSettings: {}) }
                    }
                }
                else if state != .connected { Text("Reading for the first time.") }
                else if billed.isEmpty { Text("No costs reported this month.") }
                else {
                    HStack {
                        Text(isExtra ? "This billing period, on top of your plan" : "Billed apart from your plan")
                        Spacer()
                        if tokens > 0 { Text("\(Format.tokens(tokens)) tokens").monospacedDigit() }
                    }
                }
            }
            .font(.caption11).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: state.needsKeyAccess ? .contain : .combine)
        .help(isExtra ? "Usage-based cost reported by ElevenLabs."
              : "Cost reported by \(source == .openAIAdmin ? "OpenAI" : "Anthropic") for your API organization, per UTC day. Today may be incomplete. Tokens include cache reads.")
    }
}

private struct Commands: View {
    @Environment(AppModel.self) private var model
    var openAnalytics: () -> Void
    var openSettings: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            // The window is about Claude, so only its tab offers it.
            if model.provider == .claude { Button("Claude Analytics", action: openAnalytics).buttonStyle(MenuRowStyle(symbol: "chart.bar.xaxis")) }
            if model.providers.count < Provider.allCases.count { Button("Add a Service…") { model.settingsTab = .services; openSettings() }.buttonStyle(MenuRowStyle(symbol: "plus.circle")) }
            Button("Refresh", action: model.refresh).buttonStyle(MenuRowStyle(symbol: "arrow.clockwise", key: "⌘R")).keyboardShortcut("r").disabled(model.isRefreshing)
            Separator().padding(.horizontal, -6).padding(.vertical, 6)
            Button("Settings…") { model.settingsTab = .general; openSettings() }.buttonStyle(MenuRowStyle(symbol: "gearshape", key: "⌘,")).keyboardShortcut(",")
            Button("Quit Infinity Monitor") { NSApplication.shared.terminate(nil) }.buttonStyle(MenuRowStyle(symbol: "power", key: "⌘Q")).keyboardShortcut("q")
        }
        .padding(.horizontal, 6).padding(.vertical, 6)
    }
}

/// A row that highlights like a menu item.
private struct MenuRowStyle: ButtonStyle {
    var symbol: String
    var key: String?
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, symbol: symbol, key: key) }
    private struct Inner: View {
        let configuration: Configuration
        let symbol: String
        let key: String?
        @ViewState private var hovering = false
        @Environment(\.isEnabled) private var isEnabled
        var body: some View {
            let lit = hovering && isEnabled
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 13)).frame(width: 18).accessibilityHidden(true)
                configuration.label.font(.system(size: 13))
                Spacer()
                if let key { Text(key).font(.system(size: 13)).foregroundStyle(lit ? .white : Theme.tertiary).accessibilityHidden(true) }
            }
            .foregroundStyle(lit ? .white : isEnabled ? Theme.text : Theme.tertiary)
            .padding(.horizontal, 10).frame(height: 26)
            .background(lit ? Theme.selection : .clear, in: .rect(cornerRadius: 6, style: .continuous))
            .contentShape(.rect(cornerRadius: 6))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .onHover { hovering = $0 }
        }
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
