import Foundation

/// Gemini quota of the user's Google account, as shared by Google's Antigravity apps.
///
/// Runs the installed `agy` with its read-only `/usage` command, which answers without starting a model turn.
/// The tool keeps handling the sign-in; this app never sees the credentials.
/// https://antigravity.google/docs/cli/commands/usage
public struct GeminiAdapter: UsageAdapter {
    public let source = UsageSource.gemini
    public let minimumInterval: TimeInterval = 240
    let binaries: [URL]

    /// `agy usage --json` is the same report, but only from version 1.5.22 on.
    static let arguments = ["-p", "/usage", "--output-format", "json"]

    public init(binaries: [URL]? = nil) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.binaries = binaries ?? [home.appending(path: ".gemini/bin/agy"), home.appending(path: ".local/bin/agy"),
                                     URL(filePath: "/opt/homebrew/bin/agy"), URL(filePath: "/usr/local/bin/agy")]
    }

    public func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState {
        guard configuration.geminiEnabled else { return .notConfigured }
        guard let binary = binaries.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            return .noData("Google's Antigravity CLI is not installed on this Mac.")
        }
        let output: Data
        do { output = try await Subprocess.run(binary, Self.arguments, environment: Subprocess.environment(for: binary), directory: Subprocess.workingDirectory(), timeout: 30) }
        catch is Subprocess.TimedOut { throw AdapterError("The Antigravity CLI did not respond in time.") }
        catch { throw AdapterError("The Antigravity CLI could not be run.") }
        let limits = Self.parse(output, now: now)
        guard !limits.isEmpty else { return .noData("No quota was returned. Open agy in Terminal and sign in with Google.") }
        try store.save(.init(limits: limits))
        return .connected
    }

    static func parse(_ output: Data, now: Date) -> [LimitReading] {
        let groups = (try? JSONDecoder().decode(Report.self, from: output))?.command?.data?.groups ?? []
        return groups.flatMap { group in
            (group.buckets ?? []).compactMap { b -> LimitReading? in
                // The report leaves the fraction out when it does not know it. That is not zero.
                guard let id = b.id, let left = b.remaining_fraction, left.isFinite else { return nil }
                let isGemini = id.hasPrefix("gemini")
                let window: LimitReading.Window = switch (b.window, isGemini) {
                case ("5h", true): .session
                case ("weekly", true): .weekly
                case ("5h", false): .other("\(group.name ?? id) · Session")
                case ("weekly", false): .other("\(group.name ?? id) · Week")
                default: .other(b.name ?? id)
                }
                return LimitReading(source: .gemini, kind: id, window: window, percent: min(100, max(0, (1 - left) * 100)),
                                    resetsAt: b.reset_time.flatMap(ISO8601.parse), capturedAt: now)
            }
        }
    }

    private struct Report: Decodable { var command: Command? }
    private struct Command: Decodable { var data: Payload? }
    private struct Payload: Decodable { var groups: [Group]? }
    private struct Group: Decodable { var name: String?, buckets: [Bucket]? }
    private struct Bucket: Decodable { var id: String?, name: String?, window: String?, remaining_fraction: Double?, reset_time: String? }
}
