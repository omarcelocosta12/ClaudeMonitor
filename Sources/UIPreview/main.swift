import AppKit
import MonitorCore
import MonitorUI
import SwiftUI

// Renders views with FIXTURE data for visual review. Not part of the shipped app.
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
if CommandLine.arguments.contains("--live") { try await LiveCheck.run(); exit(0) }
let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "previews")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

struct Job { var name: String; var host: NSView; var window: NSWindow }
var jobs: [Job] = []

@MainActor func render<V: View>(_ name: String, width: CGFloat? = nil, height: CGFloat? = nil, @ViewBuilder _ view: () -> V) {
    for (suffix, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
        let host = NSHostingView(rootView: view().frame(width: width).background(suffix == "dark" ? Color(white: 0.09) : Color(white: 0.95)))
        host.appearance = NSAppearance(named: appearance)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 10, height: 10), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        let fit = host.fittingSize
        window.setContentSize(NSSize(width: width ?? fit.width, height: height ?? fit.height))
        host.layoutSubtreeIfNeeded()
        jobs.append(Job(name: "\(name)-\(suffix)", host: host, window: window))
    }
}

/// Pixels per point. The website uses larger renders than the review does.
let scale = Double(ProcessInfo.processInfo.environment["PREVIEW_SCALE"] ?? "") ?? 2

/// Lets every view settle at once, then captures them all.
@MainActor func capture() throws {
    RunLoop.main.run(until: .now + 1.2)
    for job in jobs {
        let size = job.host.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
        rep.size = size
        job.host.cacheDisplay(in: job.host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: out.appending(path: "\(job.name).png"))
        print("\(job.name) \(Int(size.width))x\(Int(size.height))")
    }
}

let settings = AppSettings(defaults: UserDefaults(suiteName: "ClaudeMonitor.preview")!)
@MainActor func popover(_ m: AppModel) -> some View { PopoverView(openAnalytics: {}, openSettings: {}).environment(m) }

render("popover-full") { popover(AppModel(snapshot: Fixtures.full, settings: settings)) }
render("popover-subscription") { popover(AppModel(snapshot: Fixtures.subscription, settings: settings)) }
for p in Provider.allCases {
    let s = AppSettings(defaults: UserDefaults(suiteName: "ClaudeMonitor.preview.\(p.rawValue)")!)
    s.provider = p
    render("popover-services-\(p.rawValue)") { popover(AppModel(snapshot: Fixtures.services, settings: s)) }
}
let gpt = AppSettings(defaults: UserDefaults(suiteName: "InfinityMonitor.preview.gpt")!)
gpt.provider = .chatGPT
for (name, s) in [("paid", Fixtures.paidAPI), ("only", Fixtures.onlyAPI), ("refused", Fixtures.refusedKey)] { render("popover-api-\(name)") { popover(AppModel(snapshot: s, settings: gpt)) } }
let eleven = AppSettings(defaults: UserDefaults(suiteName: "InfinityMonitor.preview.eleven")!)
eleven.provider = .elevenLabs
render("popover-api-eleven") { popover(AppModel(snapshot: Fixtures.paidAPI, settings: eleven)) }
render("popover-api-claude") { popover(AppModel(snapshot: Fixtures.paidAPI, settings: settings)) }
render("popover-critical") { popover(AppModel(snapshot: Fixtures.critical, settings: settings)) }
render("popover-near-limit") { popover(AppModel(snapshot: Fixtures.nearLimit, settings: settings)) }
render("popover-first-use") { popover(AppModel(snapshot: Fixtures.firstUse, settings: settings)) }
render("popover-empty") { popover(AppModel(snapshot: DashboardSnapshot(), settings: settings)) }
render("popover-loading") { popover(AppModel(snapshot: DashboardSnapshot(), settings: settings, hasLoaded: false, isRefreshing: true)) }
render("popover-error") { popover(AppModel(snapshot: DashboardSnapshot(), settings: settings, fatalError: "The database file is damaged or cannot be read.")) }
for (name, s) in [("full", Fixtures.full), ("first-use", Fixtures.firstUse)] {
    render("analytics-\(name)", width: 900) { AnalyticsContent(period: .month).padding(24).environment(AppModel(snapshot: s, settings: settings)) }
}
for (name, s) in [("normal", Fixtures.full), ("critical", Fixtures.critical), ("empty", Fixtures.firstUse)] {
    render("menubar-\(name)") { MenuBarLabel().padding(6).environment(AppModel(snapshot: s, settings: settings)) }
}
let three = AppSettings(defaults: UserDefaults(suiteName: "InfinityMonitor.preview.three")!)
three.menuBarProviders = [.claude, .gemini, .elevenLabs]
render("menubar-three") { MenuBarLabel().padding(6).environment(AppModel(snapshot: Fixtures.services, settings: three)) }
render("settings-menubar") { SettingsView(tab: .general).environment(AppModel(snapshot: Fixtures.services, settings: three)) }
for tab in SettingsView.Tab.allCases { render("settings-\(tab.rawValue)") { SettingsView(tab: tab).environment(AppModel(snapshot: Fixtures.firstUse, settings: settings)) } }
try capture()
