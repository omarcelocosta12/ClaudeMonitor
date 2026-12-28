import AppKit
import MonitorCore
import SwiftUI

public struct SettingsView: View {
    @Environment(AppModel.self) private var model
    public enum Tab: String, CaseIterable, Sendable { case general, services, alerts, data }
    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 26) { ForEach(Tab.allCases, id: \.self) { TabButton(tab: $0, isSelected: $0 == model.settingsTab) { model.settingsTab = $0 } } }
                .padding(.top, 6).padding(.bottom, 10).frame(maxWidth: .infinity)
            Hairline()
            switch model.settingsTab {
            case .general: GeneralSettings()
            case .services: ServiceSettings()
            case .alerts: AlertSettings()
            case .data: DataSettings()
            }
        }
        .frame(width: 540, height: 520)
        .tint(Theme.accentFill)
        .preferredColorScheme(model.settings.appearance.scheme)
    }
}

/// No background: the selected page is only its icon and name in blue.
private struct TabButton: View {
    var tab: SettingsView.Tab
    var isSelected: Bool
    var select: (SettingsView.Tab) -> Void
    @ViewState private var hovering = false
    var body: some View {
        Button { select(tab) } label: {
            VStack(spacing: 3) {
                Image(systemName: tab.symbol).font(.system(size: 18)).frame(height: 22)
                Text(tab.title).font(.system(size: 11))
            }
            .foregroundStyle(isSelected ? Theme.link : hovering ? Theme.text : Theme.secondary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension SettingsView.Tab {
    var title: String { switch self { case .general: "General"; case .services: "Services"; case .alerts: "Notifications"; case .data: "Data" } }
    var symbol: String { switch self { case .general: "gearshape"; case .services: "gauge.with.dots.needle.33percent"; case .alerts: "bell"; case .data: "internaldrive" } }
}

extension AppearanceChoice {
    public var scheme: ColorScheme? { switch self { case .dark: .dark; case .light: .light; case .system: nil } }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @ViewState private var atLogin = false
    @ViewState private var problem: String?

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                Picker("Appearance", selection: $settings.appearance) { ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Menu bar percentage", selection: $settings.menuBarValue) { ForEach(MenuBarValue.allCases) { Text($0.title).tag($0) } }
                    Text("Of the week. Services without a weekly limit show their plan's allowance or the balance left.").font(.caption11).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Estimated value in", selection: $settings.estimateCurrency) { ForEach(EstimateCurrency.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                        .onChange(of: settings.estimateCurrency) { Task { await model.updateExchangeRate() } }
                    Text("What Claude Code tokens would cost at API prices. Euros use the daily rate of the European Central Bank.").font(.caption11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Open at login", isOn: Binding(get: { atLogin }, set: { on in
                    problem = model.setOpensAtLogin(on)
                    atLogin = model.opensAtLogin
                }))
                if let problem { ProblemText(problem) }
            }
            if model.menuBarCandidates.count > 1, settings.menuBarValue != .hidden {
                Section {
                    let shown = model.menuBarProviders
                    ForEach(model.menuBarCandidates) { p in
                        Toggle(isOn: Binding(get: { shown.contains(p) }, set: { model.setInMenuBar(p, $0) })) { Label(p.title, systemImage: p.symbol) }
                            .disabled(!shown.contains(p) && shown.count >= Provider.menuBarMaximum)
                    }
                } header: { Text("In the menu bar") } footer: { FooterText("Choose up to \(Provider.menuBarMaximum). Every connected service keeps its tab.") }
            }
            Section {
                Picker("Refresh every", selection: $settings.refreshMinutes) {
                    ForEach([1, 5, 15, 30, 60], id: \.self) { Text($0 == 60 ? "1 hour" : $0 == 1 ? "1 minute" : "\($0) minutes").tag($0) }
                }
                .onChange(of: settings.refreshMinutes) { model.reschedule() }
            } footer: {
                FooterText("Limits are read at most every 4 minutes and the API every 15, to go easy on the service. The refresh button skips this wait.")
            }
        }
        .formStyle(.grouped)
        .onAppear { atLogin = model.opensAtLogin }
    }
}

private struct ServiceSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let settings = model.settings
        Form {
            Section {
                SourceRow(source: .claudeCode, status: model.snapshot.status(.claudeCode))
                LimitToggle(provider: .claude, title: "Session and weekly limits", isOn: settings.claudePlanEnabled,
                            help: "Runs the /usage command of the installed Claude Code, with the account you are signed in to there. The app never sees your credentials.")
                KeyField(secret: .anthropicAdminKey, title: "Paid API: admin key", hint: "sk-ant-admin…",
                         help: "Reads your organization's usage and billed cost. Individual accounts do not have this kind of key.",
                         link: URL(string: "https://platform.claude.com/docs/en/manage-claude/admin-api-keys")!)
            } header: { Label(Provider.claude.title, systemImage: Provider.claude.symbol) }
            Section {
                LimitToggle(provider: .chatGPT, title: "Codex limits", isOn: settings.chatGPTEnabled,
                            help: "Asks the installed Codex, signed in with your ChatGPT plan. OpenAI does not report limits for chats in ChatGPT itself.")
                KeyField(secret: .openAIAdminKey, title: "Paid API: admin key", hint: "sk-admin-…",
                         help: "Reads what OpenAI bills your API organization, and its tokens. Only organization owners can create this key. A normal API key does not work.",
                         link: URL(string: "https://platform.openai.com/settings/organization/admin-keys")!)
            } header: { Label(Provider.chatGPT.title, systemImage: Provider.chatGPT.symbol) }
            Section {
                LimitToggle(provider: .gemini, title: "Antigravity quota", isOn: settings.geminiEnabled,
                            help: "Runs the /usage command of Google's Antigravity CLI (agy), signed in with your Google account. It does not cover chats in the Gemini app.")
                GoogleKeyField()
            } header: { Label(Provider.gemini.title, systemImage: Provider.gemini.symbol) }
            Section {
                KeyField(secret: .elevenLabsKey, title: "API key", hint: "sk_…",
                         help: "Reads your plan's credits, which the API spends too, and any cost beyond them. Create a key that can only read the user: the app needs nothing else.",
                         link: URL(string: "https://elevenlabs.io/app/settings/api-keys")!)
            } header: { Label(Provider.elevenLabs.title, systemImage: Provider.elevenLabs.symbol) }
            Section {
                KeyField(secret: .openRouterKey, title: "API key", hint: "sk-or-…", help: "Reads the credits left in your account. Organizations need a management key.",
                         link: URL(string: "https://openrouter.ai/settings/keys")!)
            } header: { Label(Provider.openRouter.title, systemImage: Provider.openRouter.symbol) }
            Section {
                KeyField(secret: .deepSeekKey, title: "API key", hint: "sk-…", help: "Reads the balance left for the API.", link: URL(string: "https://platform.deepseek.com/api_keys")!)
            } header: { Label(Provider.deepSeek.title, systemImage: Provider.deepSeek.symbol) }
            Section {
                KeyField(secret: .kimiKey, title: "API key", hint: "sk-…", help: "Reads the balance left for the API. For accounts on platform.kimi.ai, not the one for mainland China.",
                         link: URL(string: "https://platform.kimi.ai/console/api-keys")!)
            } header: { Label(Provider.kimi.title, systemImage: Provider.kimi.symbol) }
            Section {
                KeyField(secret: .deepLKey, title: "API key", hint: "…:fx on the free plan", help: "Reads the characters used of your API plan. The DeepL translator app has limits of its own, which DeepL does not report.",
                         link: URL(string: "https://www.deepl.com/your-account/keys")!)
            } header: { Label(Provider.deepL.title, systemImage: Provider.deepL.symbol) }
            Section {
                KeyField(secret: .runwayKey, title: "API key", hint: "key_…", help: "Reads the credits left for the API. They are separate from the credits of the Runway app.",
                         link: URL(string: "https://dev.runwayml.com")!)
            } header: { Label(Provider.runway.title, systemImage: Provider.runway.symbol) }
        }
        .formStyle(.grouped)
    }
}

private struct LimitToggle: View {
    var provider: Provider
    var title: String
    var isOn: Bool
    var help: String
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(title, isOn: Binding(get: { isOn }, set: { on in Task { await model.setEnabled(provider, on) } }))
            Text(help).font(.caption11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if isOn { StatusLine(state: model.snapshot.status(provider.limitSource).state) }
        }
    }
}

private struct SourceRow: View {
    var source: UsageSource
    var status: SourceStatus
    var body: some View {
        LabeledContent(source.title) { StatusLine(state: status.state) }
    }
}

/// Shown only while macOS keeps a saved key from this build.
private struct AllowButton: View {
    var source: UsageSource
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.snapshot.status(source).state.needsKeyAccess {
            Button("Allow…") { Task { await model.allowKeyAccess(for: source) } }.help("macOS asks for your Mac password. Choose Always Allow.")
        }
    }
}

private struct KeyField: View {
    var secret: Secret
    var title: String
    var hint: String
    var help: String
    var link: URL
    @Environment(AppModel.self) private var model
    @ViewState private var value = ""
    @ViewState private var isEditing = false
    @FocusState private var isFocused: Bool
    @ViewState private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.storedSecrets.contains(secret) {
                LabeledContent(title) {
                    HStack {
                        StatusLine(state: model.snapshot.status(secret.source).state)
                        AllowButton(source: secret.source)
                        Button("Remove", role: .destructive) { Task { problem = await model.removeSecret(secret) } }
                    }
                }
            } else if !isEditing {
                LabeledContent(title) { Button("Add Key…") { isEditing = true; isFocused = true }.accessibilityLabel("Add \(title)") }
            } else {
                Text(title)
                HStack {
                    SecureField("", text: $value, prompt: Text(hint)).labelsHidden().textFieldStyle(.roundedBorder).focused($isFocused).onSubmit(save).onAppear { isFocused = true }.accessibilityLabel(title)
                    Button("Cancel") { value = ""; problem = nil; isEditing = false }
                    Button("Save", action: save).disabled(value.isEmpty)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(help).font(.caption11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Link("Get a key", destination: link).font(.caption11)
            }
            if let problem { ProblemText(problem) }
        }
    }
    private func save() {
        problem = model.saveSecret(value, for: secret)
        if problem == nil { value = ""; isEditing = false }
    }
}

/// Google gives this key as a file, so it is chosen instead of pasted.
private struct GoogleKeyField: View {
    @Environment(AppModel.self) private var model
    @ViewState private var isChoosing = false
    @ViewState private var problem: String?
    var body: some View {
        let isStored = model.storedSecrets.contains(.geminiAPIKey)
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Gemini API: read-only key") {
                if isStored {
                    HStack {
                        StatusLine(state: model.snapshot.status(.geminiAPI).state)
                        AllowButton(source: .geminiAPI)
                        Button("Remove", role: .destructive) { Task { problem = await model.removeSecret(.geminiAPIKey) } }
                    }
                } else {
                    Button("Choose File…") { isChoosing = true }.accessibilityLabel("Choose the read-only key of the Gemini API")
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(isStored ? "The key is in the Keychain. Delete the file you downloaded: the app no longer needs it."
                     : "Reads today's requests and daily limits from Google Cloud, in every project you add to one metrics scope. Use a service account whose only role is Monitoring Viewer: it cannot spend money or change anything. Costs are not included, because Google shows them only on its own pages.")
                    .font(.caption11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Link("How to", destination: URL(string: "https://github.com/omarcelocosta12/InfinityMonitor#gemini-api")!).font(.caption11)
            }
            if let problem { ProblemText(problem) }
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { problem = model.saveGoogleKey(at: url) }
        }
    }
}

private struct AlertSettings: View {
    @Environment(AppModel.self) private var model
    @ViewState private var denied = false
    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                Toggle("Notify me when a limit is running out", isOn: Binding(get: { settings.notificationsEnabled }, set: { on in
                    Task { denied = !(await model.setNotifications(on)) }
                }))
                if denied {
                    HStack {
                        ProblemText("macOS is blocking notifications from this app.")
                        Spacer()
                        Link("Open System Settings", destination: URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                    }
                }
            } footer: { FooterText("Each alert arrives once per period. Only the second one makes a sound.") }
            Section("Levels") {
                ThresholdRow(title: "First alert", value: $settings.warnPercent, range: 50...90, tint: Theme.warning)
                ThresholdRow(title: "Urgent alert", value: $settings.criticalPercent, range: 91...100, tint: Theme.critical)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ThresholdRow: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var tint: Color
    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: Binding(get: { value }, set: { value = $0.rounded() }), in: range).tint(tint).frame(width: 190).labelsHidden().accessibilityLabel(title)
                Text(Format.percent(value)).monospacedDigit().frame(width: 42, alignment: .trailing)
            }
        }
    }
}

private struct DataSettings: View {
    @Environment(AppModel.self) private var model
    @ViewState private var confirming = false
    @ViewState private var problem: String?
    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                Picker("Keep history for", selection: $settings.retentionDays) {
                    Text("90 days").tag(90); Text("1 year").tag(365); Text("2 years").tag(730); Text("Forever").tag(0)
                }
                LabeledContent("Location") {
                    Button("Show in Finder") { if let url = try? MonitorStore.defaultURL() { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
                }
                LabeledContent("History on this Mac") { Button("Delete…", role: .destructive) { confirming = true } }
                if let problem { ProblemText(problem) }
            } footer: {
                FooterText("History holds counts, models, costs and limits. Never the text of your conversations. Keys stay in the macOS Keychain.")
            }
            Section("External connections") {
                Text("The app contacts only the services you save a key for: Anthropic, OpenAI, Google Cloud, ElevenLabs, OpenRouter, DeepSeek, Kimi, DeepL or Runway. Each key goes only to its own service. With estimates in euros, it also reads the public exchange rate of the European Central Bank, without sending anything about you. Other limits are requested by the tools you turn on: Claude Code, Codex and Antigravity. There is no telemetry.")
                    .font(.body12).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete all history?", isPresented: $confirming) {
            Button("Delete History", role: .destructive) { Task { problem = await model.eraseHistory() } }
        } message: { Text("This cannot be undone. The app will read again whatever is still on this Mac, but Claude Code deletes old sessions and those will be lost.") }
    }
}

private struct ProblemText: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Label(text, systemImage: "exclamationmark.triangle.fill").font(.caption11).foregroundStyle(Theme.critical) }
}

private struct FooterText: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption11).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }
}
