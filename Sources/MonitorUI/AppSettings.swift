import AppKit
import Foundation
import MonitorCore
import Observation

public enum AppearanceChoice: String, CaseIterable, Identifiable {
    case dark, light, system
    public var id: String { rawValue }
    var title: String { switch self { case .dark: "Escuro"; case .light: "Claro"; case .system: "Igual ao macOS" } }
    var nsAppearance: NSAppearance? {
        switch self { case .dark: NSAppearance(named: .darkAqua); case .light: NSAppearance(named: .aqua); case .system: nil }
    }
}

/// What the menu bar says next to the gauge.
public enum MenuBarValue: String, CaseIterable, Identifiable {
    case remaining, used, hidden
    public var id: String { rawValue }
    var title: String { switch self { case .remaining: "O que ainda está disponível"; case .used: "O que já foi usado"; case .hidden: "Só o ícone" } }
}

/// Preferences. No secrets here: those live in the Keychain.
@Observable @MainActor
public final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    public var appearance: AppearanceChoice { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    public var refreshMinutes: Int { didSet { defaults.set(refreshMinutes, forKey: "refreshMinutes") } }
    public var menuBarValue: MenuBarValue { didSet { defaults.set(menuBarValue.rawValue, forKey: "menuBarValue") } }
    public var claudePlanEnabled: Bool { didSet { defaults.set(claudePlanEnabled, forKey: "claudePlanEnabled") } }
    public var notificationsEnabled: Bool { didSet { defaults.set(notificationsEnabled, forKey: "notificationsEnabled") } }
    public var warnPercent: Double { didSet { defaults.set(warnPercent, forKey: "warnPercent") } }
    public var criticalPercent: Double { didSet { defaults.set(criticalPercent, forKey: "criticalPercent") } }
    /// 0 keeps everything.
    public var retentionDays: Int { didSet { defaults.set(retentionDays, forKey: "retentionDays") } }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: "appearance").flatMap(AppearanceChoice.init) ?? .dark
        refreshMinutes = defaults.object(forKey: "refreshMinutes") as? Int ?? 5
        // `showsPercent` is the older on/off preference.
        menuBarValue = defaults.string(forKey: "menuBarValue").flatMap(MenuBarValue.init) ?? (defaults.object(forKey: "showsPercent") as? Bool == false ? .hidden : .remaining)
        claudePlanEnabled = defaults.bool(forKey: "claudePlanEnabled")
        notificationsEnabled = defaults.bool(forKey: "notificationsEnabled")
        warnPercent = defaults.object(forKey: "warnPercent") as? Double ?? 80
        criticalPercent = defaults.object(forKey: "criticalPercent") as? Double ?? 95
        retentionDays = defaults.object(forKey: "retentionDays") as? Int ?? 365
    }
}
