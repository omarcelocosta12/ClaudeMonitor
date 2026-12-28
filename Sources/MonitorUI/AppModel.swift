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
    @ObservationIgnored private var follower: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    /// Last refresh of every source. Following Claude Code does not count, or old limits would look new.
    @ObservationIgnored private var lastRefresh = Date.distantPast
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

    /// Which page Settings opens on.
    public var settingsTab: SettingsView.Tab = .general

    /// Services with a share or a balance to show. A bill has neither.
    var menuBarCandidates: [Provider] { providers.filter(hasPlan) }
    /// The services shown in the menu bar.
    var menuBarProviders: [Provider] { Provider.inMenuBar(chosen: settings.menuBarProviders, connected: menuBarCandidates) }
    func setInMenuBar(_ provider: Provider, _ on: Bool) {
        let now = menuBarProviders.filter { $0 != provider }
        settings.menuBarProviders = on ? now + [provider] : now
    }

    /// Services with a tab: Claude always, the others once the user connects them.
    var providers: [Provider] {
        Provider.allCases.filter {
            switch $0 {
            case .claude: true
            case .chatGPT: hasPlan(.chatGPT) || hasBill(.chatGPT)
            case .gemini: hasPlan(.gemini) || hasAPILimits(.gemini)
            default: hasPlan($0)
            }
        }
    }
    /// Whether the user follows the limits of a plan. Someone may use only the paid API of a service.
    func hasPlan(_ provider: Provider) -> Bool {
        if snapshot.status(provider.limitSource).state != .notConfigured { return true }
        return switch provider {
        case .claude: true
        case .chatGPT: settings.chatGPTEnabled
        case .gemini: settings.geminiEnabled
        default: provider.key.map(storedSecrets.contains) ?? false
        }
    }
    func hasAPILimits(_ provider: Provider) -> Bool {
        guard let source = provider.apiLimitSource else { return false }
        return snapshot.status(source).state != .notConfigured || storedSecrets.contains { $0.source == source }
    }
    func hasBill(_ provider: Provider) -> Bool {
        guard let source = provider.billSource else { return false }
        // Credits cover the API too. Only what goes beyond them is billed.
        if provider == .elevenLabs { return snapshot.billed.contains { $0.source == source } }
        return snapshot.status(source).state != .notConfigured || storedSecrets.contains { $0.source == source }
    }
    var provider: Provider { providers.contains(settings.provider) ? settings.provider : .claude }

    var estimateMoney: EstimateMoney {
        settings.estimateCurrency == .usd ? .init() : .init(rate: settings.exchangeRate, isWaiting: settings.exchangeRate == nil)
    }

    /// Asks for a new rate only while estimates are in euros. On failure the last one stays, with its date.
    func updateExchangeRate() async {
        guard isLive, settings.estimateCurrency == .eur, settings.exchangeRate?.isStale(at: .now) ?? true else { return }
        if let rate = try? await ExchangeRate.latest() { settings.exchangeRate = rate }
    }

    private var configuration: MonitorConfiguration {
        .init(claudePlanEnabled: settings.claudePlanEnabled, chatGPTEnabled: settings.chatGPTEnabled, geminiEnabled: settings.geminiEnabled, retentionDays: settings.retentionDays)
    }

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

    /// Follows Claude Code while the popover is open, so the model and tokens are current. Reads only what changed in the
    /// transcripts: no network, no `claude` process.
    public func popoverOpened() {
        refreshIfStale()
        guard isLive, follower == nil else { return }
        follower = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(10), tolerance: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                await self.followClaudeCode()
            }
        }
    }
    public func popoverClosed() { follower?.cancel(); follower = nil }

    private func followClaudeCode() async {
        guard hasLoaded, !isRefreshing, let service else { return }
        let fresh = try? await service.refresh(configuration, force: false, only: .claudeCode)
        if let fresh, !isRefreshing, !Task.isCancelled, !fresh.hasSameContent(as: snapshot) { snapshot = fresh }
    }

    /// So what the popover shows when it opens is at most a minute old.
    private func refreshIfStale() {
        guard isLive, hasLoaded, Date.now.timeIntervalSince(lastRefresh) > 60 else { return }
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
                snapshot = try await service.refresh(configuration, force: force)
                hasLoaded = true
                lastRefresh = .now
                fatalError = nil
                await notifier.process(snapshot, settings: settings)
                await updateExchangeRate()
            } catch {
                fatalError = "The local database did not open. Check that the disk has free space and the app's folder is writable."
            }
        } while refreshAgain
        isRefreshing = false
    }

    private func openService() throws -> MonitorService {
        if let service { return service }
        let s = MonitorService(store: try MonitorStore(url: MonitorStore.defaultURL()), adapters: [
            ClaudeCodeAdapter(), ClaudePlanAdapter(), AnthropicAdminAdapter(secrets: keychain),
            ChatGPTAdapter(), OpenAIAdminAdapter(secrets: keychain), GeminiAdapter(), GeminiAPIAdapter(secrets: keychain), ElevenLabsAdapter(secrets: keychain), DeepLAdapter(secrets: keychain),
        ] + BalanceAdapter.Service.allCases.map { BalanceAdapter($0, secrets: keychain) })
        service = s
        return s
    }

    // MARK: Settings actions

    /// Stores a credential and reads its source at once. Returns an error message, or nil.
    func saveSecret(_ value: String, for secret: Secret) -> String? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "Enter the key first." }
        do {
            try keychain.save(value, for: secret)
            storedSecrets.insert(secret)
            refresh()
            return nil
        } catch { return error.localizedDescription }
    }

    /// Keeps only the fields the app needs from the key file. The file itself stays where it is, for the user to delete.
    func saveGoogleKey(at url: URL) -> String? {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let key = try GoogleServiceAccount(try file.read(upToCount: 65_536) ?? Data()).forKeychain()
            return saveSecret(key, for: .geminiAPIKey)
        } catch let e as AdapterError { return e.localizedDescription } catch { return "The file could not be read." }
    }

    /// Lets macOS ask for permission to read a saved key. This is the only place that can show that dialog.
    func allowKeyAccess(for source: UsageSource) async {
        guard isLive, let secret = storedSecrets.first(where: { $0.source == source }) else { return }
        let keychain = keychain
        // On its own thread, because it waits for the user.
        let allowed = await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: (try? keychain.requestAccess(to: secret)) != nil) }
        }
        if allowed { refresh() }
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

    /// Turns a service's limits on or off. Turning one off deletes what it had stored. The services with an API key are on while they have one.
    func setEnabled(_ provider: Provider, _ on: Bool) async {
        switch provider {
        case .claude: settings.claudePlanEnabled = on
        case .chatGPT: settings.chatGPTEnabled = on
        case .gemini: settings.geminiEnabled = on
        default: return
        }
        if !on, isLive { try? await openService().forget(provider.limitSource) }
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
        catch { return "The history could not be deleted." }
    }

    var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }
    func setOpensAtLogin(_ on: Bool) -> String? {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; return nil }
        catch { return "macOS refused. Move the app to the Applications folder and try again." }
    }
}

extension Secret {
    var source: UsageSource {
        switch self { case .anthropicAdminKey: .claudeAdmin; case .openAIAdminKey: .openAIAdmin; case .elevenLabsKey: .elevenLabs
        case .openRouterKey: .openRouter; case .deepSeekKey: .deepSeek; case .kimiKey: .kimi; case .deepLKey: .deepL; case .runwayKey: .runway; case .geminiAPIKey: .geminiAPI }
    }
}
