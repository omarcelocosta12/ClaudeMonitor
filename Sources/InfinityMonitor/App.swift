import AppKit
import MonitorCore
import MonitorUI
import SwiftUI

@main
struct InfinityMonitorApp: App {
    private let model: AppModel

    init() {
        model = AppModel(settings: AppSettings())
        model.start()
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverRoot().environment(model)
        } label: {
            MenuBarLabel().environment(model)
        }
        .menuBarExtraStyle(.window)

        Window("Infinity Monitor", id: "analytics") {
            AnalyticsView().environment(model)
        }
        .defaultSize(width: 1080, height: 740)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Settings { SettingsView().environment(model) }
    }
}

private struct PopoverRoot: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        PopoverView(openAnalytics: {
            dismiss()
            openWindow(id: "analytics")
            // A menu bar app is not active by default, so its windows would open behind others.
            NSApp.activate()
        }, openSettings: {
            dismiss()
            openSettings()
            NSApp.activate()
        })
        .fitsMenuBarWindow(appearance: model.settings.appearance.nsAppearance)
        .preferredColorScheme(model.settings.appearance.scheme)
        .onAppear(perform: model.refreshIfStale)
        .task { await model.followClaudeCode() }
    }
}
