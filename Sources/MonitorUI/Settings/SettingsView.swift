import AppKit
import MonitorCore
import SwiftUI

public struct SettingsView: View {
    @Environment(AppModel.self) private var model
    public enum Tab: String, CaseIterable, Sendable { case general, services, alerts, data }
    @ViewState private var tab: Tab
    public init(tab: Tab = .services) { _tab = ViewState(initialValue: tab) }

    public var body: some View {
        TabView(selection: $tab) {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag(Tab.general)
            ServiceSettings().tabItem { Label("Services", systemImage: "gauge.with.dots.needle.33percent") }.tag(Tab.services)
            AlertSettings().tabItem { Label("Notifications", systemImage: "bell") }.tag(Tab.alerts)
            DataSettings().tabItem { Label("Data", systemImage: "internaldrive") }.tag(Tab.data)
        }
        .frame(width: 540, height: 520)
        .tint(Theme.accentFill)
        .preferredColorScheme(model.settings.appearance.scheme)
    }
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
                Picker("Appearance", selection: $settings.appearance) { ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) } }
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Menu bar percentage", selection: $settings.menuBarValue) { ForEach(MenuBarValue.allCases) { Text($0.title).tag($0) } }
                    Text("Of the week. ElevenLabs has no weekly limit, so it shows the plan's credits.").font(.caption11).foregroundStyle(.secondary)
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
            Section("Claude") {
                SourceRow(source: .claudeCode, status: model.snapshot.status(.claudeCode))
                LimitToggle(provider: .claude, title: "Session and weekly limits", isOn: settings.claudePlanEnabled,
                            help: "Runs the /usage command of the installed Claude Code, with the account you are signed in to there. The app never sees your credentials.")
                KeyField(secret: .anthropicAdminKey, title: "Paid API: admin key", hint: "sk-ant-admin…",
                         help: "Reads your organization's usage and billed cost. Individual accounts do not have this kind of key.",
                         link: URL(string: "https://platform.claude.com/docs/en/manage-claude/admin-api-keys")!)
            }
            Section("ChatGPT") {
                LimitToggle(provider: .chatGPT, title: "Codex limits", isOn: settings.chatGPTEnabled,
                            help: "Asks the installed Codex, signed in with your ChatGPT plan. OpenAI does not report limits for chats in ChatGPT itself.")
                KeyField(secret: .openAIAdminKey, title: "Paid API: admin key", hint: "sk-admin-…",
                         help: "Reads what OpenAI bills your API organization, and its tokens. Only organization owners can create this key. A normal API key does not work.",
                         link: URL(string: "https://platform.openai.com/settings/organization/admin-keys")!)
            }
            Section("Gemini") {
                LimitToggle(provider: .gemini, title: "Antigravity quota", isOn: settings.geminiEnabled,
                            help: "Runs the /usage command of Google's Antigravity CLI (agy), signed in with your Google account. It does not cover chats in the Gemini app.")
                HStack(alignment: .firstTextBaseline) {
                    Text("Paid API: Google shows Gemini API costs only on its own pages, so the app cannot read them.").font(.caption11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Link("Open AI Studio", destination: URL(string: "https://aistudio.google.com/usage")!).font(.caption11)
                }
            }
            Section("ElevenLabs") {
                KeyField(secret: .elevenLabsKey, title: "API key", hint: "sk_…",
                         help: "Reads your plan's credits, which the API spends too, and any cost beyond them. Create a key that can only read the user: the app needs nothing else.",
                         link: URL(string: "https://elevenlabs.io/app/settings/api-keys")!)
            }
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

private struct KeyField: View {
    var secret: Secret
    var title: String
    var hint: String
    var help: String
    var link: URL
    @Environment(AppModel.self) private var model
    @ViewState private var value = ""
    @ViewState private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.storedSecrets.contains(secret) {
                LabeledContent(title) {
                    HStack {
                        StatusLine(state: model.snapshot.status(secret.source).state)
                        Button("Remove", role: .destructive) { Task { problem = await model.removeSecret(secret) } }
                    }
                }
            } else {
                Text(title)
                HStack {
                    SecureField("", text: $value, prompt: Text(hint)).labelsHidden().textFieldStyle(.roundedBorder).onSubmit(save).accessibilityLabel(title)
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
        if problem == nil { value = "" }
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
                Text("The app contacts api.anthropic.com, api.openai.com and api.elevenlabs.io, and only if you save a key for them. Other limits are requested by the tools you turn on: Claude Code, Codex and Antigravity. There is no telemetry.")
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
