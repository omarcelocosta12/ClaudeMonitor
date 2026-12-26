import Foundation
import MonitorCore
import Observation
import ServiceManagement

/// Presentation state shared by the popover, the analytics window and settings.
@Observable @MainActor
public final class AppModel {
    public private(set) var snapshot: DashboardSnapshot
    public private(set) var isRefreshing: Bool
    /// False until the first read of the local database finishes.
    public private(set) var hasLoaded: Bool
    /// A failure that affects the whole app, such as a database that cannot be opened.
    public private(set) var fatalError: String?
    public let settings: AppSettings
    /// Which credentials exist. The values stay in the Keychain.
    public private(set) var storedSecrets: Set<Secret> = []

    @ObservationIgnored private let isLive: Bool
    @ObservationIgnored private var service: MonitorService?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private let keychain = KeychainStore()
    @ObservationIgnored private let notifier = Notifier()

    /// Live model, backed by the local database.
    public init(settings: AppSettings) {
        snapshot = DashboardSnapshot()
        self.settings = settings
        isRefreshing = false
        hasLoaded = false
        isLive = true
        storedSecrets = Set(Secret.allCases.filter(keychain.contains))
    }

    /// Fixed state for previews. Never touches the disk or the network.
    public init(snapshot: DashboardSnapshot, settings: AppSettings, hasLoaded: Bool = true, isRefreshing: Bool = false, fatalError: String? = nil) {
        self.snapshot = snapshot
        self.settings = settings
        self.hasLoaded = hasLoaded
        self.isRefreshing = isRefreshing
        self.fatalError = fatalError
        isLive = false
    }

    /// The limit shown in the menu bar.
    public var headline: LimitReading? { snapshot.tightestLimit }

    // MARK: Refreshing

    public func start() {
        guard isLive, loop == nil else { return }
        loop = Task { [weak self] in
            await self?.run(force: true)
            while !Task.isCancelled {
                // The tolerance lets macOS group this wake-up with others.
                let seconds = Double(max(1, self?.settings.refreshMinutes ?? 5) * 60)
                try? await Task.sleep(for: .seconds(seconds), tolerance: .seconds(seconds * 0.1))
                guard !Task.isCancelled else { return }
                await self?.run(force: false)
            }
        }
    }

    /// Restarts the timer after the interval changes.
    public func reschedule() { loop?.cancel(); loop = nil; start() }

    public func refresh() { Task { await run(force: true) } }

    /// Called when the popover opens, so what it shows is at most a minute old.
    public func refreshIfStale() {
        guard isLive, hasLoaded, Date.now.timeIntervalSince(snapshot.generatedAt) > 60 else { return }
        Task { await run(force: false) }
    }

    private func run(force: Bool) async {
        guard isLive else { return }
        // A request that arrives mid-refresh may carry new settings, so it runs afterwards instead of being dropped.
        guard !isRefreshing else { refreshAgain = refreshAgain || force; return }
        isRefreshing = true
        repeat {
            refreshAgain = false
            do {
                let service = try openService()
                if !hasLoaded, let cached = try? await service.snapshot(), !cached.daily.isEmpty { snapshot = cached; hasLoaded = true }
                snapshot = try await service.refresh(.init(claudePlanEnabled: settings.claudePlanEnabled, retentionDays: settings.retentionDays), force: force)
                hasLoaded = true
                fatalError = nil
                await notifier.process(snapshot, settings: settings)
            } catch {
                fatalError = "A base de dados local não abriu. Confirma que há espaço em disco e que a pasta da app permite escrita."
            }
        } while refreshAgain
        isRefreshing = false
    }

    private func openService() throws -> MonitorService {
        if let service { return service }
        let s = MonitorService(store: try MonitorStore(url: MonitorStore.defaultURL()), adapters: [
            ClaudeCodeAdapter(), ClaudePlanAdapter(), AnthropicAdminAdapter(secrets: keychain),
        ])
        service = s
        return s
    }

    // MARK: Settings actions

    /// Stores a credential and reads its source at once. Returns an error message, or nil.
    func saveSecret(_ value: String, for secret: Secret) -> String? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "Escreve a chave primeiro." }
        do {
            try keychain.save(value, for: secret)
            storedSecrets.insert(secret)
            refresh()
            return nil
        } catch { return error.localizedDescription }
    }

    /// Deletes a credential and the data that came with it.
    func removeSecret(_ secret: Secret) async -> String? {
        do {
            try keychain.delete(secret)
            storedSecrets.remove(secret)
            let service = try openService()
            try await service.forget(secret.source)
            refresh()
            return nil
        } catch { return error.localizedDescription }
    }

    func setPlanEnabled(_ on: Bool) async {
        settings.claudePlanEnabled = on
        if !on, isLive { try? await openService().forget(.claudePlan) }
        refresh()
    }

    func setNotifications(_ on: Bool) async -> Bool {
        guard on else { settings.notificationsEnabled = false; return true }
        let allowed = await notifier.authorize()
        settings.notificationsEnabled = allowed
        return allowed
    }

    func eraseHistory() async -> String? {
        do { try await openService().eraseHistory(); snapshot = DashboardSnapshot(); hasLoaded = false; refresh(); return nil }
        catch { return "Não consegui apagar o histórico." }
    }

    var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }
    func setOpensAtLogin(_ on: Bool) -> String? {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; return nil }
        catch { return "O macOS recusou. Move a app para a pasta Aplicações e tenta de novo." }
    }
}

extension Secret {
    var source: UsageSource {
        switch self { case .anthropicAdminKey: .claudeAdmin }
    }
}
