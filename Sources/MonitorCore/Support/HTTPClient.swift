import Foundation

/// Small JSON-over-HTTPS client. Refuses redirects, so a credential header never follows one to another host.
public struct HTTPClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    let transport: Transport

    public init(transport: @escaping Transport) { self.transport = transport }

    public static let live: HTTPClient = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.httpCookieStorage = nil
        c.urlCache = nil
        c.waitsForConnectivity = false
        let session = URLSession(configuration: c, delegate: NoRedirects(), delegateQueue: nil)
        return HTTPClient { request in
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AdapterError("The server sent an invalid response.") }
            return (data, http)
        }
    }()

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil }
    }

    func get<T: Decodable>(_ base: String, query: [URLQueryItem], headers: [String: String], as: T.Type) async throws -> T {
        var c = URLComponents(string: base)!
        c.queryItems = query
        // URLComponents leaves "+" alone, and servers read it as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var r = URLRequest(url: c.url!)
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        return try await send(r)
    }

    func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data: Data, http: HTTPURLResponse
        do { (data, http) = try await transport(request) }
        catch let e as URLError {
            throw AdapterError(e.code == .notConnectedToInternet ? "No internet connection." : "The server could not be reached.")
        }
        guard http.statusCode == 200 else { throw HTTPFailure(status: http.statusCode, reason: HTTPFailure.reason(in: data)) }
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw AdapterError("The server replied in an unexpected format.") }
    }
}

struct HTTPFailure: Error, Equatable {
    var status: Int
    /// The service's own code for the refusal, such as "invalid_api_key". For decisions only: never shown or stored.
    var reason: String?
    static func reason(in data: Data) -> String? {
        struct Body: Decodable { struct Detail: Decodable { var status: String? }; var detail: Detail? }
        if let status = (try? JSONDecoder().decode(Body.self, from: data))?.detail?.status { return status }
        // Google: a word when it refuses a token, an object everywhere else.
        struct Word: Decodable { var error: String }
        if let word = (try? JSONDecoder().decode(Word.self, from: data))?.error { return word }
        struct Google: Decodable { struct Problem: Decodable { struct Info: Decodable { var reason: String? }; var status: String?, details: [Info]? }; var error: Problem }
        let google = (try? JSONDecoder().decode(Google.self, from: data))?.error
        return google?.details?.compactMap(\.reason).first ?? google?.status
    }
    /// Turns a status into words. `denied` says what the credential needs.
    func explained(denied: String) -> AdapterError {
        switch status {
        case 401: AdapterError("Key rejected")
        case 403: AdapterError(denied)
        case 429: AdapterError("Too many requests. The app will try again later.")
        case 500...: AdapterError("Service unavailable (\(status))")
        default: AdapterError("Request rejected (\(status))")
        }
    }
}

/// How far back an API source should read: everything once, then a short overlap for restated days.
enum FetchWindow {
    static func start(store: MonitorStore, source: UsageSource, now: Date) throws -> Date {
        let first = Days.last(90, endingAt: now, in: Days.utc)[0]
        let start = try store.lastSuccess()[source].map { max(first, Days.key($0.addingTimeInterval(-2 * 86400), in: Days.utc)) } ?? first
        return Days.date(start, in: Days.utc)!
    }
}
