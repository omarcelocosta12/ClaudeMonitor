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
                PopoverHeader()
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
            Notice(symbol: "externaldrive.badge.exclamationmark", title: "Não consegui abrir os dados", message: error,
                   action: ("Tentar de novo", model.refresh))
        } else if !model.hasLoaded {
            FirstLoad()
        } else {
            VStack(spacing: 10) {
                ClaudeCard(snapshot: model.snapshot, settings: model.settings, now: now, openSettings: openSettings)
                HistoryCard(snapshot: model.snapshot, period: $period)
                CostStrip(snapshot: model.snapshot)
            }
        }
    }
}

private struct PopoverHeader: View {
    var body: some View {
        HStack(spacing: 9) {
            AppMark(size: 24)
            Text("ClaudeMonitor").font(.system(size: 14, weight: .semibold))
            Spacer()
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
                    Text("Claude").font(.cardTitle)
                    Spacer()
                    StatusLine(state: snapshot.status(.claudeCode).state)
                }
                if limits.isEmpty {
                    PlanPrompt(state: plan.state, isBusy: model.isRefreshing) {
                        settings.claudePlanEnabled = true
                        model.refresh()
                    }
                } else {
                    HStack(spacing: 0) {
                        ring(session, title: "Sessão", size: size).frame(maxWidth: .infinity)
                        ring(week, title: "Semana", size: size).frame(maxWidth: .infinity)
                        if let third { ring(third, title: third.title, size: size).frame(maxWidth: .infinity) }
                    }
                    ForEach(third == nil ? others : []) { l in LimitRow(limit: l, tint: Theme.violet, severity: severity(l), now: now) }
                    if case .failed(let why) = plan.state {
                        Label("\(why) Valores de \(Format.ago(limits.map(\.capturedAt).max() ?? now, from: now)).", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption11).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Hairline()
                let today = snapshot.totals([.claudeCode], days: Days.last(1, endingAt: snapshot.generatedAt))
                let context = snapshot.contexts.first { $0.source == .claudeCode }
                HStack(alignment: .top) {
                    Figure(label: "Tokens hoje", value: today.records > 0 ? Format.tokens(today.tokens.total) : nil)
                        .help("Inclui leituras e escritas de cache.")
                    Figure(label: "Respostas hoje", value: today.records > 0 ? Format.full(today.requests) : nil)
                    Figure(label: "Contexto em uso", value: context.map { Format.tokens($0.tokens) })
                        .help("Tokens de entrada da última resposta do Claude Code. O tamanho da janela não vem nos registos, por isso não há percentagem.")
                }
            }
        }
    }

    private func severity(_ l: LimitReading) -> Severity { .init(percent: l.percent, warn: settings.warnPercent, critical: settings.criticalPercent) }

    private func ring(_ l: LimitReading?, title: String, size: CGFloat) -> some View {
        RingGauge(percent: l?.percent, title: title,
                  caption: l?.resetsAt.map { (size < 80 ? "em " : "repõe em ") + "\(Format.remaining(until: $0, from: now))" } ?? (l == nil ? "não reportado" : "sem hora"),
                  tint: Theme.violet, severity: l.map(severity) ?? .normal, size: size)
        .help(l?.resetsAt.map { "Repõe \(Format.dateTime($0))" } ?? "")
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
            Button(state == .notConfigured ? "Ativar" : "Repetir", action: enable)
                .buttonStyle(PillButtonStyle(prominent: state == .notConfigured)).disabled(isBusy)
        }
    }
    private var title: String { state == .notConfigured ? "Limites de sessão e semana" : "Limites indisponíveis" }
    private var message: String {
        switch state {
        case .notConfigured: "A app pergunta ao Claude Code instalado. Não gasta tokens."
        case .noData(let m), .failed(let m): m
        case .connected: "O período anterior terminou. Atualiza para ver o novo."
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
                        Text("Claude Code neste Mac").font(.caption11).foregroundStyle(Theme.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(Format.tokens(total)).font(.figure).contentTransition(.numericText(value: Double(total)))
                            Text("tokens").font(.caption11).foregroundStyle(Theme.secondary)
                        }
                    }
                    Spacer()
                    PeriodPicker(selection: $period)
                }
                if total == 0 {
                    Text(snapshot.status(.claudeCode).state == .connected ? "Sem atividade neste período." : snapshot.status(.claudeCode).state.label)
                        .font(.caption11).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity, minHeight: 80)
                } else {
                    UsageChart(bars: bars, tint: Theme.violet, height: 80)
                }
            }
        }
        .zIndex(1)
    }
}

/// This month's estimate and bill, side by side and never combined.
private struct CostStrip: View {
    var snapshot: DashboardSnapshot
    var body: some View {
        let start = String(Days.key(snapshot.generatedAt).prefix(8)) + "01"
        let days = Days.last(31, endingAt: snapshot.generatedAt).filter { $0 >= start }
        let t = snapshot.totals([.claudeCode], days: days)
        let billed = snapshot.billedTotals(from: start)
        Card {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                Figure(label: "Estimado este mês", value: t.records > 0 ? t.estimate.map { Format.money($0) } : nil,
                       note: t.unpricedRecords > 0 ? "\(Format.full(t.unpricedRecords)) respostas sem preço" : "Claude Code a preço de API")
                    .help("Tokens multiplicados pelo preço de tabela da API. Numa subscrição, não é o que pagas.")
                Rectangle().fill(Theme.hairline).frame(width: 1, height: 46)
                Figure(label: "Faturado este mês", value: billed.isEmpty ? nil : Format.money(billed),
                       note: billed.isEmpty ? "requer chave de admin." : "API da Anthropic")
                    .help("Custo comunicado pela API de administração da Anthropic. Não inclui subscrições.")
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
            .keyboardShortcut("r").help("Atualizar agora (⌘R)").accessibilityLabel("Atualizar agora")
            Text(model.isRefreshing ? "A atualizar…" : lastUpdate).font(.caption11).foregroundStyle(Theme.secondary).monospacedDigit().padding(.leading, 2)
            Spacer()
            Button(action: openAnalytics) { Label("Análise", systemImage: "chart.bar.xaxis") }
                .buttonStyle(PillButtonStyle()).help("Abrir a análise completa")
            Button(action: openSettings) { Image(systemName: "gearshape") }
                .buttonStyle(IconButtonStyle()).keyboardShortcut(",").help("Definições (⌘,)").accessibilityLabel("Definições")
            Button { NSApplication.shared.terminate(nil) } label: { Image(systemName: "power") }
                .buttonStyle(IconButtonStyle()).keyboardShortcut("q").help("Sair (⌘Q)").accessibilityLabel("Sair do ClaudeMonitor")
        }
        .padding(.horizontal, 8).frame(height: 44)
    }

    private var lastUpdate: String {
        guard let d = model.snapshot.statuses.values.compactMap(\.lastSuccess).max() else { return "Ainda sem dados" }
        return "Atualizado \(Format.ago(d, from: now))"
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
            Text("A ler o histórico deste Mac").font(.cardTitle)
            Text("Só acontece na primeira vez. Depois a app lê apenas o que mudou.").font(.body12).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 60).padding(.horizontal, 24)
    }
}
