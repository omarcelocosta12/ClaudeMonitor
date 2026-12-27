import Foundation

/// Codex limits of the user's ChatGPT plan.
///
/// Asks the installed `codex` through its app server, the interface OpenAI documents for other apps.
/// Codex keeps handling the sign-in; this app never sees the credentials. Chat messages in ChatGPT have no such report.
/// https://github.com/openai/codex/tree/main/codex-rs/app-server
public struct ChatGPTAdapter: UsageAdapter {
    public let source = UsageSource.chatGPT
    public let minimumInterval: TimeInterval = 240
    let binaries: [URL]

    static let requests = Data(#"""
        {"id":0,"method":"initialize","params":{"clientInfo":{"name":"infinitymonitor","title":"Infinity Monitor","version":"1"}}}
        {"method":"initialized"}
        {"id":1,"method":"account/rateLimits/read"}

        """#.utf8)

    public init(binaries: [URL]? = nil) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.binaries = binaries ?? [URL(filePath: "/opt/homebrew/bin/codex"), URL(filePath: "/usr/local/bin/codex"), home.appending(path: ".local/bin/codex"),
                                     URL(filePath: "/Applications/Codex.app/Contents/Resources/codex")]
    }

    public func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState {
        guard configuration.chatGPTEnabled else { return .notConfigured }
        guard let binary = binaries.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            return .noData("Codex is not installed on this Mac.")
        }
        let line: Data?
        do {
            line = try await Subprocess.ask(binary, ["app-server"], send: Self.requests, environment: Subprocess.environment(for: binary),
                                            directory: Subprocess.workingDirectory(), timeout: 30) { Self.answer($0) != nil }
        } catch is Subprocess.TimedOut { throw AdapterError("Codex did not respond in time.") }
        catch { throw AdapterError("Codex could not be run.") }
        guard let answer = line.flatMap(Self.answer) else { throw AdapterError("This version of Codex does not report limits. Update it.") }
        let limits = Self.limits(answer, now: now)
        guard !limits.isEmpty else { return .noData("Codex returned no limits. Sign in with ChatGPT in Terminal: codex login") }
        try store.save(.init(limits: limits))
        return .connected
    }

    /// The reply to the limits request. Notifications and other replies are skipped.
    static func answer(_ line: Data) -> Answer? {
        guard let a = try? JSONDecoder().decode(Answer.self, from: line), a.id == 1 else { return nil }
        return a
    }

    static func limits(_ answer: Answer, now: Date) -> [LimitReading] {
        guard let r = answer.result else { return [] }
        let buckets = r.rateLimitsByLimitId.map { $0.sorted { ($0.key == "codex" ? "" : $0.key) < ($1.key == "codex" ? "" : $1.key) } } ?? []
        let all = buckets.isEmpty ? [("codex", r.rateLimits)].compactMap { k, v in v.map { (k, $0) } } : buckets.map { ($0.key, $0.value) }
        return all.flatMap { id, s -> [LimitReading] in
            let isMain = id == "codex" || all.count == 1
            return [s.primary, s.secondary].compactMap { w -> LimitReading? in
                guard let w, w.usedPercent.isFinite else { return nil }
                let name = s.limitName ?? id
                let window: LimitReading.Window = switch w.windowDurationMins {
                case 300: isMain ? .session : .other("\(name) · Session")
                case 10080: isMain ? .weekly : .other("\(name) · Week")
                default: .other(w.windowDurationMins.map { "\(isMain ? "Codex" : name) · \($0 >= 1440 ? "\($0 / 1440) d" : "\(max(1, $0 / 60)) h")" } ?? name)
                }
                return LimitReading(source: .chatGPT, kind: "\(id):\(w.windowDurationMins ?? 0)", window: window, percent: max(0, w.usedPercent),
                                    resetsAt: w.resetsAt.map { Date(timeIntervalSince1970: $0) }, capturedAt: now)
            }
        }
    }

    struct Answer: Decodable { var id: Int?, result: Result? }
    struct Result: Decodable { var rateLimits: Snapshot?, rateLimitsByLimitId: [String: Snapshot]? }
    struct Snapshot: Decodable { var limitName: String?, primary: Window?, secondary: Window? }
    struct Window: Decodable { var usedPercent: Double, windowDurationMins: Int?, resetsAt: Double? }
}
