import Foundation
import MonitorCore
import UserNotifications

/// Sends limit notifications through macOS. Needs a bundled app: the framework stops unbundled processes.
@MainActor
final class Notifier {
    private let defaults = UserDefaults.standard
    private var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }

    /// Asks for permission. False when the user has said no.
    func authorize() async -> Bool { (try? await center?.requestAuthorization(options: [.alert, .sound])) ?? false }

    func process(_ s: DashboardSnapshot, settings: AppSettings) async {
        guard settings.notificationsEnabled, let center else { return }
        var sent = defaults.stringArray(forKey: "sentAlerts") ?? []
        for a in LimitAlerts.evaluate(s.limits, warn: settings.warnPercent, critical: settings.criticalPercent, sent: Set(sent), now: s.generatedAt) {
            let c = UNMutableNotificationContent()
            c.title = "\(a.limit.source.provider.title): \(a.limit.title.lowercased()) at \(Format.percent(a.limit.percent))"
            c.body = a.limit.resetsAt.map { "Resets in \(Format.remaining(until: $0, from: s.generatedAt)), \(Format.dateTime($0))." } ?? "No reset time was reported."
            if a.level == .critical { c.sound = .default }
            do { try await center.add(UNNotificationRequest(identifier: a.key, content: c, trigger: nil)); sent.append(a.key) } catch { continue }
        }
        defaults.set(Array(sent.suffix(200)), forKey: "sentAlerts")
    }
}
