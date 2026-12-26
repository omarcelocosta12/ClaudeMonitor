import AppKit
import MonitorCore
import SwiftUI

public struct SettingsView: View {
    @Environment(AppModel.self) private var model
    public enum Tab: String, CaseIterable, Sendable { case general, claude, alerts, data }
    @ViewState private var tab: Tab
    public init(tab: Tab = .claude) { _tab = ViewState(initialValue: tab) }

    public var body: some View {
        TabView(selection: $tab) {
            GeneralSettings().tabItem { Label("Geral", systemImage: "gearshape") }.tag(Tab.general)
            ClaudeSettings().tabItem { Label("Claude", systemImage: "gauge.with.dots.needle.33percent") }.tag(Tab.claude)
            AlertSettings().tabItem { Label("Notificações", systemImage: "bell") }.tag(Tab.alerts)
            DataSettings().tabItem { Label("Dados", systemImage: "internaldrive") }.tag(Tab.data)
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
                Picker("Aspeto", selection: $settings.appearance) { ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) } }
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Percentagem na barra de menus", selection: $settings.menuBarValue) { ForEach(MenuBarValue.allCases) { Text($0.title).tag($0) } }
                    Text("Usa o limite mais apertado, entre a sessão e a semana.").font(.caption11).foregroundStyle(.secondary)
                }
                Toggle("Abrir ao iniciar sessão", isOn: Binding(get: { atLogin }, set: { on in
                    problem = model.setOpensAtLogin(on)
                    atLogin = model.opensAtLogin
                }))
                if let problem { ProblemText(problem) }
            }
            Section {
                Picker("Atualizar a cada", selection: $settings.refreshMinutes) {
                    ForEach([1, 5, 15, 30, 60], id: \.self) { Text($0 == 60 ? "1 hora" : $0 == 1 ? "1 minuto" : "\($0) minutos").tag($0) }
                }
                .onChange(of: settings.refreshMinutes) { model.reschedule() }
            } footer: {
                FooterText("Os limites do Claude são lidos no máximo a cada 4 minutos e a API a cada 15, para respeitar o serviço. O botão de atualizar ignora esta espera.")
            }
        }
        .formStyle(.grouped)
        .onAppear { atLogin = model.opensAtLogin }
    }
}

private struct ClaudeSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let s = model.snapshot
        Form {
            Section {
                SourceRow(source: .claudeCode, status: s.status(.claudeCode))
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Limites de sessão e semana", isOn: Binding(get: { model.settings.claudePlanEnabled }, set: { on in Task { await model.setPlanEnabled(on) } }))
                    Text("Executa o comando /usage do Claude Code instalado, com a sessão que já lá tens. A app nunca vê as tuas credenciais.")
                        .font(.caption11).foregroundStyle(.secondary)
                    if model.settings.claudePlanEnabled { StatusLine(state: s.status(.claudePlan).state) }
                }
                KeyField(secret: .anthropicAdminKey, title: "Chave de administração da API", hint: "sk-ant-admin…",
                         help: "Lê o uso e o custo faturado da organização. As contas individuais não têm este tipo de chave.",
                         link: URL(string: "https://platform.claude.com/docs/en/manage-claude/admin-api-keys")!)
            }
        }
        .formStyle(.grouped)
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
                        Button("Remover", role: .destructive) { Task { problem = await model.removeSecret(secret) } }
                    }
                }
            } else {
                Text(title)
                HStack {
                    SecureField("", text: $value, prompt: Text(hint)).labelsHidden().textFieldStyle(.roundedBorder).onSubmit(save).accessibilityLabel(title)
                    Button("Guardar", action: save).disabled(value.isEmpty)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(help).font(.caption11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Link("Obter chave", destination: link).font(.caption11)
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
                Toggle("Avisar quando um limite estiver a acabar", isOn: Binding(get: { settings.notificationsEnabled }, set: { on in
                    Task { denied = !(await model.setNotifications(on)) }
                }))
                if denied {
                    HStack {
                        ProblemText("O macOS está a bloquear as notificações desta app.")
                        Spacer()
                        Link("Abrir Definições do Sistema", destination: URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                    }
                }
            } footer: { FooterText("Cada aviso chega uma vez por período. Só o segundo tem som.") }
            Section("Níveis") {
                ThresholdRow(title: "Primeiro aviso", value: $settings.warnPercent, range: 50...90, tint: Theme.warning)
                ThresholdRow(title: "Aviso urgente", value: $settings.criticalPercent, range: 91...100, tint: Theme.critical)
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
                Picker("Guardar o histórico durante", selection: $settings.retentionDays) {
                    Text("90 dias").tag(90); Text("1 ano").tag(365); Text("2 anos").tag(730); Text("Sempre").tag(0)
                }
                LabeledContent("Localização") {
                    Button("Mostrar no Finder") { if let url = try? MonitorStore.defaultURL() { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
                }
                LabeledContent("Histórico deste Mac") { Button("Apagar…", role: .destructive) { confirming = true } }
                if let problem { ProblemText(problem) }
            } footer: {
                FooterText("O histórico guarda contagens, modelos, custos e limites. Nunca o texto das conversas. As chaves ficam no Porta-chaves do macOS.")
            }
            Section("Ligações externas") {
                Text("A app só contacta api.anthropic.com, e só se guardares uma chave. Os limites do plano são pedidos pelo Claude Code. Não há telemetria.")
                    .font(.body12).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Apagar todo o histórico?", isPresented: $confirming) {
            Button("Apagar histórico", role: .destructive) { Task { problem = await model.eraseHistory() } }
        } message: { Text("Não dá para anular. A app volta a ler o que ainda existir neste Mac, mas o Claude Code apaga as sessões antigas e essas perdem-se.") }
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
