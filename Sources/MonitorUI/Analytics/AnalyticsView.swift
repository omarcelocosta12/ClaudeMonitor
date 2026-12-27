import MonitorCore
import SwiftUI

public struct AnalyticsView: View {
    @Environment(AppModel.self) private var model
    @ViewState private var period: Period = .month
    public init() {}

    public var body: some View {
        ScrollView { AnalyticsContent(period: period).padding(Theme.Space.xl) }
            .background(Backdrop(opacity: 1))
            .toolbar {
                ToolbarItem { PeriodPicker(selection: $period, options: [.day, .week, .month, .quarter]) }
                ToolbarItem {
                    Button("Refresh", systemImage: "arrow.clockwise", action: model.refresh).disabled(model.isRefreshing).keyboardShortcut("r")
                }
            }
            .frame(minWidth: 760, minHeight: 560)
            .tint(Theme.accentFill)
            .preferredColorScheme(model.settings.appearance.scheme)
    }
}

/// Content on its own, so it can be rendered outside a window.
public struct AnalyticsContent: View {
    @Environment(AppModel.self) private var model
    var period: Period
    public init(period: Period) { self.period = period }

    public var body: some View {
        Group {
            if let error = model.fatalError {
                Notice(symbol: "externaldrive.badge.exclamationmark", title: "Your data could not be opened", message: error, action: ("Try Again", model.refresh))
            } else {
                UsagePage(snapshot: model.snapshot, settings: model.settings, period: period)
            }
        }
        .environment(\.estimateMoney, model.estimateMoney)
        .foregroundStyle(Theme.text)
        .frame(maxWidth: 1100)
        .frame(maxWidth: .infinity)
    }
}

extension DashboardSnapshot {
    func hasData(_ source: UsageSource) -> Bool { daily.contains { $0.source == source } }
}
