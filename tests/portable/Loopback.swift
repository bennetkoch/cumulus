import Foundation
import FoundationNetworking

// Linux FoundationNetworking does not provide URLSession.bytes(for:).
// This disposable test adapter only accepts the loopback lab. Like the Apple
// transport it disables redirects, cookies, credentials and response caching.
// It checks length after buffering, never use it for an untrusted endpoint.
extension Wire {
    static func transmit(_ request: URLRequest, limit: Int) async throws -> Result {
        guard let target = request.url, target.host == "127.0.0.1",
            target.scheme == "http", target.port == 56286, !request.httpShouldHandleCookies
        else { throw CumulusIssue.endpoint }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 45
        config.connectionProxyDictionary = [:]
        let client = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { client.invalidateAndCancel() }
        do {
            try Task.checkCancellation()
            let (data, response) = try await client.data(for: request)
            guard let http = response as? HTTPURLResponse, http.url == target,
                response.expectedContentLength <= limit, data.count <= limit
            else { throw CheckpointIssue.unavailable }
            try Task.checkCancellation()
            return Result(code: http.statusCode, data: data)
        } catch is CancellationError { throw CancellationError() } catch { throw CheckpointIssue.unavailable }
    }
}
