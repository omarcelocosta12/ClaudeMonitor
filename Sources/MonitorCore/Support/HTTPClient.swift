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
            guard let http = response as? HTTPURLResponse else { throw AdapterError("Resposta inválida do servidor.") }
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
            throw AdapterError(e.code == .notConnectedToInternet ? "Sem ligação à Internet." : "Não consegui contactar o servidor.")
        }
        guard http.statusCode == 200 else { throw HTTPFailure(status: http.statusCode) }
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw AdapterError("O servidor respondeu num formato inesperado.") }
    }
}

struct HTTPFailure: Error, Equatable {
    var status: Int
    /// Turns a status into words. `denied` says what the credential needs.
    func explained(denied: String) -> AdapterError {
        switch status {
        case 401: AdapterError("Credencial recusada")
        case 403: AdapterError(denied)
        case 429: AdapterError("Demasiados pedidos. Volto a tentar mais tarde.")
        case 500...: AdapterError("Serviço indisponível (\(status))")
        default: AdapterError("Pedido recusado (\(status))")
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
