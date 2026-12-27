import Foundation

/// Requests of the day to the Gemini API against their daily limit, per project and model, from Google Cloud Monitoring.
/// Google applies these limits to each project. One key covers them all: the metrics scope of its project can include others.
/// https://docs.cloud.google.com/monitoring/settings
/// Read only: the token carries just the `monitoring.read` scope, and the key needs just the Monitoring Viewer role.
/// https://docs.cloud.google.com/monitoring/api/metrics_gcp_d_h#gcp-generativelanguage
public struct GeminiAPIAdapter: UsageAdapter {
    public let source = UsageSource.geminiAPI
    public let minimumInterval: TimeInterval = 15 * 60
    let secrets: any SecretReading
    let http: HTTPClient
    /// One per usage tier. A project counts against the one it is in.
    static let metrics = ["generate_content_free_tier_requests", "generate_content_free_plus_tier_request_count", "generate_requests_per_model",
                          "generate_content_paid_tier_2_requests", "generate_content_paid_tier_3_requests"]

    public init(secrets: any SecretReading, http: HTTPClient = .live) { self.secrets = secrets; self.http = http }

    public func collect(into store: MonitorStore, configuration: MonitorConfiguration, now: Date) async throws -> ConnectionState {
        guard let saved = try secrets.read(.geminiAPIKey), !saved.isEmpty else { return .notConfigured }
        let account = try GoogleServiceAccount(Data(saved.utf8))
        let token = try await accessToken(account, now: now)
        let day = Self.quotaDay(at: now)
        // Whole minutes, so one alignment period covers the day exactly.
        let seconds = Int(now.timeIntervalSince(day.start) / 60) * 60
        guard seconds >= 60 else { return .noData("A new day has just begun for Google's limits.") }
        let end = day.start.addingTimeInterval(Double(seconds))

        struct Row: Hashable { var project: String, model: String }
        var tightest: [Row: (used: Int, total: Int)] = [:]
        for metric in Self.metrics {
            let used = try await series(metric + "/usage", from: day.start, to: end, seconds: seconds, aligner: "ALIGN_SUM", reducer: "REDUCE_SUM", account, token)
                .filter { $0.value > 0 }
            guard !used.isEmpty else { continue }
            let limits = try await series(metric + "/limit", from: end.addingTimeInterval(-3600), to: end, seconds: 3600, aligner: "ALIGN_NEXT_OLDER", reducer: "REDUCE_MAX", account, token)
            for (name, amount) in used {
                // No limit, or one too large to be real, leaves nothing to take a share of.
                guard let total = limits[name], total > 0, total < 1_000_000_000_000 else { continue }
                let row = Row(project: name.project, model: name.model)
                if let known = tightest[row], Double(known.used) / Double(known.total) >= Double(amount) / Double(total) { continue }
                tightest[row] = (amount, total)
            }
        }
        guard !tightest.isEmpty else { return .noData("Google counts no requests against a daily limit today.") }
        let several = Set(tightest.keys.map(\.project)).count > 1
        try store.save(.init(limits: tightest.map { row, a in
            LimitReading(source: source, kind: "\(row.project)|\(row.model)", window: .other(several ? "\(row.model) · \(row.project)" : row.model),
                         percent: Double(a.used) / Double(a.total) * 100, resetsAt: day.end, capturedAt: now, amount: .init(used: a.used, total: a.total))
        }))
        return .connected
    }

    /// Google resets daily limits at midnight in California.
    static func quotaDay(at now: Date) -> DateInterval {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar.dateInterval(of: .day, for: now)!
    }

    struct Name: Hashable { var project: String, model: String, limit: String }

    private func series(_ metric: String, from start: Date, to end: Date, seconds: Int, aligner: String, reducer: String,
                        _ account: GoogleServiceAccount, _ token: String) async throws -> [Name: Int] {
        let query = [URLQueryItem(name: "filter", value: "metric.type = \"generativelanguage.googleapis.com/quota/\(metric)\" AND metric.labels.limit_name = has_substring(\"PerDay\")"),
                     .init(name: "interval.startTime", value: start.formatted(.iso8601)), .init(name: "interval.endTime", value: end.formatted(.iso8601)),
                     .init(name: "aggregation.alignmentPeriod", value: "\(seconds)s"), .init(name: "aggregation.perSeriesAligner", value: aligner),
                     .init(name: "aggregation.crossSeriesReducer", value: reducer),
                     .init(name: "aggregation.groupByFields", value: "resource.labels.resource_container"), .init(name: "aggregation.groupByFields", value: "metric.labels.model"), .init(name: "aggregation.groupByFields", value: "metric.labels.limit_name")]
        var out: [Name: Int] = [:], page: String?
        repeat {
            let r: Page
            do {
                r = try await http.get("https://monitoring.googleapis.com/v3/projects/\(account.project_id)/timeSeries", query: query + (page.map { [.init(name: "pageToken", value: $0)] } ?? []),
                                       headers: ["Authorization": "Bearer \(token)"], as: Page.self)
            } catch let f as HTTPFailure {
                // A metric the project has never used may not exist for it yet.
                if f.status == 404 { return [:] }
                throw f.reason == "SERVICE_DISABLED" ? AdapterError("The key works, but the Cloud Monitoring API is off in this project. Turn it on in Google Cloud.")
                    : f.explained(denied: "The key works, but it needs the Monitoring Viewer role in this project.")
            }
            for s in r.timeSeries ?? [] {
                guard let model = s.metric.labels?["model"], let limit = s.metric.labels?["limit_name"], let value = s.points.first?.value.number else { continue }
                let project = (s.resource?.labels?["resource_container"] ?? s.resource?.labels?["project_id"] ?? account.project_id).replacingOccurrences(of: "projects/", with: "")
                out[Name(project: project, model: model, limit: limit)] = value
            }
            guard let next = r.nextPageToken, !next.isEmpty, next != page else { break }
            page = next
        } while true
        return out
    }

    private func accessToken(_ account: GoogleServiceAccount, now: Date) async throws -> String {
        // Fixed address: the key file names one too, but a file must not decide where a signed request goes.
        var r = URLRequest(url: URL(string: GoogleServiceAccount.tokenURL)!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=\(try account.assertion(scope: "https://www.googleapis.com/auth/monitoring.read", now: now))".utf8)
        do { let t: Token = try await http.send(r); return t.access_token }
        catch let f as HTTPFailure {
            throw f.reason == "invalid_grant" ? AdapterError("Google does not accept this key. It may have been deleted, or this Mac's clock is wrong.") : f.explained(denied: "Key rejected")
        }
    }

    struct Token: Decodable { var access_token: String }
    struct Page: Decodable { var timeSeries: [Series]?, nextPageToken: String? }
    struct Series: Decodable {
        struct Metric: Decodable { var labels: [String: String]? }
        struct Point: Decodable { var value: Value }
        /// Whole numbers arrive as text.
        struct Value: Decodable { var int64Value: String?, doubleValue: Double?; var number: Int? { int64Value.flatMap(Int.init) ?? doubleValue.flatMap { Int(exactly: $0.rounded()) } } }
        var metric: Metric, resource: Metric?, points: [Point]
    }
}
