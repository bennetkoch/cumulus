import CryptoKit
import Foundation

/// Optional single-user cloud slot. A verified Auth user provides a short-lived session.
public struct PrivateStore: Sendable {
    var wire = Wire.direct
    private let project: String
    private let owner: UUID
    private let key: SymmetricKey
    private let session: String
    private let publishable: String
    struct Row: Codable {
        let owner_id: UUID
        let revision: Int
        let sealed: String?
    }
    public struct Reading: Sendable {
        public let revision: Int
        public let snapshot: Checkpoint?
    }
    public init(project: String, owner: UUID, key: SymmetricKey, publishable: String, userSession: String) throws {
        _ = try Slot(project: project, owner: owner, revision: 0)
        guard key.bitCount == 256, publishable.utf8.count <= 160,
            publishable.range(of: #"^sb_publishable_[A-Za-z0-9_-]{10,130}\z"#, options: .regularExpression) != nil,
            userSession.utf8.count <= 16384,
            userSession.range(of: #"^[\w-]+\.[\w-]+\.[\w-]+\z"#, options: .regularExpression) != nil
        else { throw CheckpointIssue.keys }
        let parts = userSession.split(separator: ".")
        var base = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base.utf8.count % 4 != 0 { base += "=" }
        // Client-side mismatch guard only. Supabase verifies the signed token and enforces RLS.
        guard let body = Data(base64Encoded: base),
            let claims = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            claims["role"] as? String == "authenticated", claims["is_anonymous"] as? Bool == false,
            claims["iss"] as? String == "https://\(project).supabase.co/auth/v1",
            claims["sub"] as? String == owner.uuidString.lowercased(),
            let exp = claims["exp"] as? Int, exp > Int(Date().timeIntervalSince1970)
        else { throw CheckpointIssue.keys }
        self.project = project
        self.owner = owner
        self.key = key
        session = userSession
        self.publishable = publishable
    }
    func request(previous: Int? = nil, snapshot: Checkpoint? = nil) throws -> URLRequest {
        var endpoint = "https://\(project).supabase.co/rest/v1/kontur_snapshots?select=owner_id,revision,sealed"
        if let previous { endpoint += "&revision=eq.\(previous)" }
        guard let url = URL(string: endpoint) else { throw CheckpointIssue.context }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        r.setValue(publishable, forHTTPHeaderField: "apikey")
        r.setValue("Bearer " + session, forHTTPHeaderField: "Authorization")
        r.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        r.httpShouldHandleCookies = false
        if let previous {
            let next = try Slot(project: project, owner: owner, revision: previous).next()
            let sealed = try snapshot?.seal(key: key, for: next)
            r.httpMethod = "PATCH"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue("return=representation", forHTTPHeaderField: "Prefer")
            let change: [String: Any] = ["revision": next.revision, "sealed": sealed.map { $0 as Any } ?? NSNull()]
            r.httpBody = try JSONSerialization.data(withJSONObject: change)
        } else {
            r.httpMethod = "GET"
        }
        return r
    }
    func parse(_ data: Data, expected: Int?, floor: Int) throws -> Reading {
        guard data.count <= 65536, let rows = try? JSONDecoder().decode([Row].self, from: data),
            rows.count == 1, let row = rows.first, row.owner_id == owner, row.revision >= floor,
            expected == nil || row.revision == expected
        else { throw CheckpointIssue.conflict }
        let slot = try Slot(project: project, owner: owner, revision: row.revision)
        return Reading(
            revision: row.revision, snapshot: try row.sealed.map { try Checkpoint.open($0, key: key, for: slot) })
    }
    private func perform(_ r: URLRequest, expected: Int?, floor: Int) async throws -> Reading {
        let response = try await wire.send(r, 65536)
        guard response.code == 200 else { throw CheckpointIssue.unavailable }
        return try parse(response.data, expected: expected, floor: floor)
    }
    public func read(minimumRevision: Int) async throws -> Reading {
        try await perform(request(), expected: nil, floor: minimumRevision)
    }
    public func replace(_ report: Checkpoint?, after previous: Int) async throws -> Reading {
        let write = try request(previous: previous, snapshot: report)
        let result = try await perform(write, expected: previous + 1, floor: previous)
        guard result.snapshot?.goal == report?.goal, result.snapshot?.data == report?.data else {
            throw CheckpointIssue.conflict
        }
        return result
    }
}
