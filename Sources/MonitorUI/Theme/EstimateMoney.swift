import MonitorCore
import SwiftUI

public enum EstimateCurrency: String, CaseIterable, Identifiable {
    case eur, usd
    public var id: String { rawValue }
    var title: String { self == .eur ? "Euros" : "US dollars" }
    /// Euros where the Mac's region uses them.
    static var preferred: EstimateCurrency { Locale.current.currency?.identifier == "EUR" ? .eur : .usd }
}

/// Shows list-price estimates, which are in dollars, in the chosen currency. Never used for billed amounts.
struct EstimateMoney: Equatable {
    /// Nil shows dollars: the user chose them, or there is no rate yet.
    var rate: ExchangeRate?
    /// Euros were chosen but no rate has arrived.
    var isWaiting = false

    func value(_ dollars: Double) -> Double { rate.map { dollars / $0.dollarsPerEuro } ?? dollars }
    /// Formats an amount already converted with `value`.
    func label(_ converted: Double) -> String { Format.money(converted, rate == nil ? "USD" : "EUR") }
    func text(_ dollars: Double) -> String { label(value(dollars)) }
    var note: String? {
        if let rate { return "ECB rate, \(Days.date(rate.day)?.formatted(.dateTime.day().month(.abbreviated).locale(Format.locale)) ?? rate.day)" }
        return isWaiting ? "No euro rate yet" : nil
    }
}

extension EnvironmentValues {
    private struct Key: EnvironmentKey { static let defaultValue = EstimateMoney() }
    var estimateMoney: EstimateMoney {
        get { self[Key.self] }
        set { self[Key.self] = newValue }
    }
}
