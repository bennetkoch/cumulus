import Foundation

/// A per-request session for the two fixed-origin adapters. No cache, cookies,
/// redirects, authentication fallback, shared credential store or body logging.
struct Wire: Sendable {
    struct Result: Sendable {
        let code: Int
        let data: Data
    }
    let send: @Sendable (URLRequest, Int) async throws -> Result
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) { completionHandler(nil) }
    }
    static let direct = Wire { r, limit in
        guard let url = r.url, url.scheme == "https", url.port == nil, url.user == nil, url.password == nil,
            let host = url.host,
            host == "api.enablebanking.com"
                || host.range(of: #"^[a-z0-9]{20}\.supabase\.co\z"#, options: .regularExpression) != nil,
            !r.httpShouldHandleCookies, (1...Importer.limit).contains(limit)
        else { throw CheckpointIssue.unavailable }
        return try await transmit(r, limit: limit)
    }

    // Only an explicit, validated sync configuration can reach a custom host.
    // Legacy bank and owner traffic continues to use the stricter direct allowlist.
    static func cloud(_ endpoint: SyncEndpoint) -> Wire {
        Wire { request, limit in
            guard let url = request.url, let origin = URL(string:endpoint.origin),
                  url.scheme == origin.scheme, url.host == origin.host, url.port == origin.port,
                  url.user == nil, url.password == nil, url.fragment == nil,
                  url.absoluteString.hasPrefix(endpoint.origin + "/"),
                  ["/auth/v1/", "/rest/v1/", "/functions/v1/cumulus-billing"].contains(where: { url.path.hasPrefix($0) }),
                  request.value(forHTTPHeaderField:"apikey") == endpoint.publishable,
                  !request.httpShouldHandleCookies, (1...8_400_000).contains(limit)
            else { throw CumulusIssue.endpoint }
            return try await transmit(request, limit:limit)
        }
    }
    private static func transmit(_ r: URLRequest, limit: Int) async throws -> Result {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 45
        let client = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { client.invalidateAndCancel() }
        do {
            try Task.checkCancellation()
            let (stream, response) = try await client.bytes(for: r)
            guard let http = response as? HTTPURLResponse, http.url == r.url,
                response.expectedContentLength <= limit
            else { throw CheckpointIssue.unavailable }
            var data = Data()
            for try await byte in stream {
                guard data.count < limit else { throw CheckpointIssue.unavailable }
                data.append(byte)
            }
            try Task.checkCancellation()
            return Result(code: http.statusCode, data: data)
        } catch is CancellationError { throw CancellationError() } catch { throw CheckpointIssue.unavailable }
    }
}
