import AppKit
import Foundation
import MonitorCore
import Observation

public enum AppearanceChoice: String, CaseIterable, Identifiable {
    case dark, light, system
    public var id: String { rawValue }
    var title: String { switch self { case .dark: "Dark"; case .light: "Light"; case .system: "Match macOS" } }
    public var nsAppearance: NSAppearance? {
        switch self { case .dark: NSAppearance(named: .darkAqua); case .light: NSAppearance(named: .aqua); case .system: nil }
    }
}

/// What the menu bar says next to the gauge.
public enum MenuBarValue: String, CaseIterable, Identifiable {
    case remaining, used, hidden
    public var id: String { rawValue }
    var title: String { switch self { case .remaining: "What is left"; case .used: "What is used"; case .hidden: "Icon only" } }
}

/// Preferences. No secrets here: those live in the Keychain.
@Observable @MainActor
public final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    public var appearance: AppearanceChoice { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    public var refreshMinutes: Int { didSet { defaults.set(refreshMinutes, forKey: "refreshMinutes") } }
    public var menuBarValue: MenuBarValue { didSet { defaults.set(menuBarValue.rawValue, forKey: "menuBarValue") } }
    /// Currency of estimates. Bills keep the currency they were charged in.
    public var estimateCurrency: EstimateCurrency { didSet { defaults.set(estimateCurrency.rawValue, forKey: "estimateCurrency") } }
    public var exchangeRate: ExchangeRate? { didSet { defaults.set(try? JSONEncoder().encode(exchangeRate), forKey: "exchangeRate") } }
    public var claudePlanEnabled: Bool { didSet { defaults.set(claudePlanEnabled, forKey: "claudePlanEnabled") } }
    public var chatGPTEnabled: Bool { didSet { defaults.set(chatGPTEnabled, forKey: "chatGPTEnabled") } }
    public var geminiEnabled: Bool { didSet { defaults.set(geminiEnabled, forKey: "geminiEnabled") } }
    /// The open tab.
    public var provider: Provider { didSet { defaults.set(provider.rawValue, forKey: "provider") } }
    /// The services the user picked for the menu bar. Nil until they choose.
    public var menuBarProviders: [Provider]? { didSet { defaults.set(menuBarProviders?.map(\.rawValue), forKey: "menuBarProviders") } }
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
        estimateCurrency = defaults.string(forKey: "estimateCurrency").flatMap(EstimateCurrency.init) ?? .preferred
        exchangeRate = defaults.data(forKey: "exchangeRate").flatMap { try? JSONDecoder().decode(ExchangeRate.self, from: $0) }
        claudePlanEnabled = defaults.bool(forKey: "claudePlanEnabled")
        chatGPTEnabled = defaults.bool(forKey: "chatGPTEnabled")
        geminiEnabled = defaults.bool(forKey: "geminiEnabled")
        provider = defaults.string(forKey: "provider").flatMap(Provider.init) ?? .claude
        menuBarProviders = defaults.stringArray(forKey: "menuBarProviders")?.compactMap(Provider.init)
        notificationsEnabled = defaults.bool(forKey: "notificationsEnabled")
        warnPercent = defaults.object(forKey: "warnPercent") as? Double ?? 80
        criticalPercent = defaults.object(forKey: "criticalPercent") as? Double ?? 95
        retentionDays = defaults.object(forKey: "retentionDays") as? Int ?? 365
    }
}
