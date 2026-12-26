import Foundation

/// Session and weekly limits of the user's Claude plan.
///
/// Runs the installed, unmodified `claude` binary with its local `/usage` command and reads the structured
/// `usage_report` it prints. Claude Code keeps handling the sign-in; this app never sees the credentials.
/// Report format: https://code.claude.com/docs/en/agent-sdk/typescript (SDKUsageReport, marked experimental).
public struct ClaudePlanAdapter: UsageAdapter {
    public let source = UsageSource.claudePlan
    public let minimumInterval: TimeInterval = 240
    let binaries: [URL]

    static let arguments = ["-p", "/usage", "--output-format", "stream-json", "--verbose", "--no-session-persistence", "--safe-mode", "--strict-mcp-config"]

    public init(binaries: [URL]? = nil) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.binaries = binaries ?? [home.appending(path: ".local/bin/claude"), URL(filePath: "/opt/homebrew/bin/claude"),
                                     URL(filePath: "/usr/local/bin/claude"), home.appending(path: ".claude/local/claude")]
    }

    public func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState {
        guard configuration.claudePlanEnabled else { return .notConfigured }
        guard let binary = binaries.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            return .noData("Não encontrei o Claude Code instalado.")
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let dir = FileManager.default.temporaryDirectory.appending(path: "ClaudeMonitor-cli", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // A minimal environment: no API keys or tokens inherited from wherever the app was launched.
        let env = ["HOME": home.path, "USER": NSUserName(), "LANG": "en_US.UTF-8", "TMPDIR": NSTemporaryDirectory(),
                   "PATH": "\(binary.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
        let output: Data
        do { output = try await Subprocess.run(binary, Self.arguments, environment: env, directory: dir, timeout: 30) }
        catch is Subprocess.TimedOut { throw AdapterError("O Claude Code não respondeu a tempo.") }
        catch { throw AdapterError("Não consegui executar o Claude Code.") }
        switch Self.parse(output, now: now) {
        case .limits(let l):
            try store.save(.init(limits: l))
            return .connected
        case .unavailable: return .noData("O Claude Code não devolveu limites. Inicia sessão com a tua subscrição no Terminal: claude auth login")
        case .unsupported: throw AdapterError("Esta versão do Claude Code não comunica limites. Atualiza-o.")
        }
    }

    enum Outcome: Equatable { case limits([LimitReading]), unavailable, unsupported }

    static func parse(_ output: Data, now: Date) -> Outcome {
        let decoder = JSONDecoder()
        for line in output.split(separator: 0x0A) {
            guard let report = (try? decoder.decode(Message.self, from: Data(line)))?.usage_report else { continue }
            guard let rows = report.rate_limits?.limits else { return .unavailable }
            let limits = rows.compactMap { r -> LimitReading? in
                guard let kind = r.kind, let percent = r.percent, percent.isFinite else { return nil }
                let scope = r.scope?.label
                let window: LimitReading.Window = switch kind {
                case "session": .session
                case "weekly_all": .weekly
                case "weekly_scoped": .weeklyScoped(scope)
                default: .other(scope ?? kind.replacingOccurrences(of: "_", with: " ").capitalized)
                }
                return LimitReading(source: .claudePlan, kind: scope.map { "\(kind):\($0)" } ?? kind, window: window, percent: max(0, percent),
                                    resetsAt: r.resets_at.flatMap(ISO8601.parse), capturedAt: now)
            }
            return limits.isEmpty ? .unavailable : .limits(limits)
        }
        return .unsupported
    }

    private struct Message: Decodable { var usage_report: Report? }
    private struct Report: Decodable { var rate_limits: Limits? }
    private struct Limits: Decodable { var limits: [Row]? }
    private struct Row: Decodable { var kind: String?, percent: Double?, resets_at: String?, scope: Scope? }

    /// The documentation names `scope` without giving its shape, so accept text or an object that names itself.
    private struct Scope: Decodable {
        var label: String?
        init(from decoder: any Decoder) throws {
            if let s = try? decoder.singleValueContainer().decode(String.self) { label = s; return }
            label = Self.name(in: try? decoder.container(keyedBy: Key.self))
        }
        private static func name(in c: KeyedDecodingContainer<Key>?) -> String? {
            guard let c else { return nil }
            for k in ["display_name", "name", "model", "id"] {
                if let s = try? c.decode(String.self, forKey: Key(k)) { return s }
                if let inner = name(in: try? c.nestedContainer(keyedBy: Key.self, forKey: Key(k))) { return inner }
            }
            return nil
        }
        private struct Key: CodingKey {
            var stringValue: String; var intValue: Int? { nil }
            init(_ s: String) { stringValue = s }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }
    }
}
