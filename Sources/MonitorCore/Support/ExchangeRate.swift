import Foundation

/// The euro reference rate of the European Central Bank, published on working days. Used only to show estimates in euros.
/// https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates
public struct ExchangeRate: Codable, Equatable, Sendable {
    public var dollarsPerEuro: Double
    /// The day the bank set the rate, not the day the app read it.
    public var day: String
    public var fetchedAt: Date
    public init(dollarsPerEuro: Double, day: String, fetchedAt: Date) { self.dollarsPerEuro = dollarsPerEuro; self.day = day; self.fetchedAt = fetchedAt }

    public func isStale(at now: Date) -> Bool { now.timeIntervalSince(fetchedAt) > 12 * 3600 }

    public static func latest(http: HTTPClient = .live, now: Date = .now) async throws -> ExchangeRate {
        let (data, response) = try await http.transport(URLRequest(url: URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")!))
        guard response.statusCode == 200, let rate = parse(String(decoding: data, as: UTF8.self), now: now) else { throw AdapterError("The exchange rate could not be read.") }
        return rate
    }

    static func parse(_ xml: String, now: Date) -> ExchangeRate? {
        guard let day = xml.firstMatch(of: /time=['"](\d{4}-\d{2}-\d{2})['"]/)?.1,
              let value = xml.firstMatch(of: /currency=['"]USD['"]\s+rate=['"]([0-9.]+)['"]/)?.1, let rate = Double(value), rate > 0 else { return nil }
        return .init(dollarsPerEuro: rate, day: String(day), fetchedAt: now)
    }
}
