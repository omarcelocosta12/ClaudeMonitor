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

if let i = CommandLine.arguments.firstIndex(of: "--bench") { try await Bench.run(CommandLine.arguments[i + 1]); exit(0) }
if CommandLine.arguments.contains("--window") { exit(WindowCheck.run() ? 0 : 1) }

let settings = AppSettings(defaults: UserDefaults(suiteName: "ClaudeMonitor.preview")!)
settings.estimateCurrency = .usd
@MainActor func popover(_ m: AppModel) -> some View { PopoverView(openAnalytics: {}, openSettings: {}).environment(m) }

@MainActor func settingsPage(_ tab: SettingsView.Tab, _ s: DashboardSnapshot, _ settings: AppSettings) -> some View {
    let m = AppModel(snapshot: s, settings: settings)
    m.settingsTab = tab
    return SettingsView().environment(m)
}

render("popover-full") { popover(AppModel(snapshot: Fixtures.full, settings: settings)) }
render("popover-subscription") { popover(AppModel(snapshot: Fixtures.subscription, settings: settings)) }
for p in Provider.allCases {
    let s = AppSettings(defaults: UserDefaults(suiteName: "ClaudeMonitor.preview.\(p.rawValue)")!)
    s.provider = p
    s.estimateCurrency = .usd
    render("popover-services-\(p.rawValue)") { popover(AppModel(snapshot: Fixtures.services, settings: s)) }
}
let euro = AppSettings(defaults: UserDefaults(suiteName: "InfinityMonitor.preview.euro")!)
euro.estimateCurrency = .eur
euro.exchangeRate = ExchangeRate(dollarsPerEuro: 1.1, day: "2026-12-24", fetchedAt: .now)
render("popover-short-screen") { PopoverView(room: 640, openAnalytics: {}, openSettings: {}).environment(AppModel(snapshot: Fixtures.paidAPI, settings: settings)) }
render("popover-euro") { popover(AppModel(snapshot: Fixtures.subscription, settings: euro)) }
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
for (name, p, s) in [("openrouter", Provider.openRouter, Fixtures.everything), ("deepseek", .deepSeek, Fixtures.everything), ("deepl", .deepL, Fixtures.everything), ("stale", .openRouter, Fixtures.staleBalance), ("failed", .openRouter, Fixtures.noBalance), ("gemini-api", .gemini, Fixtures.geminiAPI()), ("gemini-api-only", .gemini, Fixtures.geminiAPI(only: true)), ("gemini-api-refused", .gemini, Fixtures.geminiAPI(only: true, failed: true)), ("elevenlabs-refused", .elevenLabs, Fixtures.refusedElevenLabs), ("locked", .elevenLabs, Fixtures.locked(.elevenLabs)), ("locked-empty", .elevenLabs, Fixtures.locked(.elevenLabs, empty: true)), ("locked-balance", .openRouter, Fixtures.locked(.openRouter)), ("locked-bill", .chatGPT, Fixtures.locked(.openAIAdmin))] {
    let c = AppSettings(defaults: UserDefaults(suiteName: "InfinityMonitor.preview.all.\(name)")!)
    c.provider = p
    c.menuBarProviders = [.claude, .openRouter, .runway]
    render("popover-all-\(name)") { popover(AppModel(snapshot: s, settings: c)) }
    if name == "openrouter" { render("menubar-balance") { MenuBarLabel().padding(6).environment(AppModel(snapshot: s, settings: c)) } }
}
let bright = AppSettings(defaults: UserDefaults(suiteName: "InfinityMonitor.preview.bright")!)
bright.appearance = .light
render("settings-bright") { settingsPage(.general, Fixtures.services, bright) }
render("settings-bright-services") { settingsPage(.services, Fixtures.services, bright) }
let three = AppSettings(defaults: UserDefaults(suiteName: "InfinityMonitor.preview.three")!)
three.menuBarProviders = [.claude, .gemini, .elevenLabs]
var hidden = settings; hidden.menuBarValue = .hidden
render("menubar-hidden") { MenuBarLabel().padding(6).environment(AppModel(snapshot: Fixtures.services, settings: hidden)) }
render("menubar-nothing") { MenuBarLabel().padding(6).environment(AppModel(snapshot: DashboardSnapshot(generatedAt: Fixtures.now), settings: hidden)) }
render("menubar-three") { MenuBarLabel().padding(6).environment(AppModel(snapshot: Fixtures.services, settings: three)) }
render("settings-menubar") { settingsPage(.general, Fixtures.services, three) }
for tab in SettingsView.Tab.allCases { render("settings-\(tab.rawValue)") { settingsPage(tab, Fixtures.firstUse, settings) } }
try capture()
