import CryptoKit
import Foundation

public enum CumulusHost: String, Codable, Sendable {
    case selfHosted = "self_hosted"
    case managed
}

public struct SyncEndpoint: Sendable, Equatable, Codable {
    public let origin: String
    public let publishable: String
    public let mode: CumulusHost
    public var host: String { URL(string: origin)?.host ?? "" }

    public init(url: String, publishable: String, mode: CumulusHost = .selfHosted) throws {
        let input = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let expanded =
            input.range(of: #"^[a-z0-9]{20}\z"#, options: .regularExpression) == nil
            ? input : "https://\(input).supabase.co"
        guard expanded.utf8.count < 320, expanded.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
            !expanded.contains("%"), !expanded.contains("\\"),
            let parts = URLComponents(string: expanded),
            let host = parts.host?.lowercased(), parts.user == nil, parts.password == nil,
            host.range(of: #"^[a-z0-9](?:[a-z0-9.-]{0,251}[a-z0-9])?\z"#, options: .regularExpression) != nil,
            !host.contains(".."), host.contains("."),
            parts.query == nil, parts.fragment == nil, ["", "/"].contains(parts.path),
            parts.port.map({ (1...65535).contains($0) }) ?? true
        else { throw CumulusIssue.endpoint }
        var secure = parts.scheme == "https"
        #if DEBUG
            if host == "127.0.0.1", parts.port != nil, parts.scheme == "http" { secure = true }
        #endif
        let normalized = (parts.scheme ?? "") + "://" + host + (parts.port.map { ":" + String($0) } ?? "")
        guard secure, expanded.lowercased() == normalized || expanded.lowercased() == normalized + "/" else {
            throw CumulusIssue.endpoint
        }
        let key = publishable.trimmingCharacters(in: .whitespacesAndNewlines)
        let modern = key.range(of: #"^sb_publishable_[A-Za-z0-9_-]{10,160}\z"#, options: .regularExpression) != nil
        // Legacy compatibility for self-hosted Supabase gateways. Only anon is
        // allowed. A public key is not proof of identity or authorization.
        let legacy = mode == .selfHosted && Self.claims(key)?["role"] as? String == "anon"
        guard modern || legacy else { throw CumulusIssue.credential }
        origin = normalized
        self.publishable = key
        self.mode = mode
    }
    static func claims(_ token: String) -> [String: Any]? {
        guard token.utf8.count <= 16384,
            token.range(of: #"^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\z"#, options: .regularExpression)
                != nil
        else { return nil }
        var base = token.split(separator: ".")[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(
            of: "_", with: "/")
        while base.count % 4 != 0 { base += "=" }
        guard let body = Data(base64Encoded: base) else { return nil }
        return try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            url: c.decode(String.self, forKey: .origin), publishable: c.decode(String.self, forKey: .publishable),
            mode: c.decode(CumulusHost.self, forKey: .mode))
    }
    public static func managed(bundle: Bundle = .main) -> Self? {
        guard let u = bundle.object(forInfoDictionaryKey: "CumulusCloudURL") as? String,
            let key = bundle.object(forInfoDictionaryKey: "CumulusPublishableKey") as? String
        else { return nil }
        return try? Self(url: u, publishable: key, mode: .managed)
    }
}

public struct CumulusAccess: Decodable, Sendable, Equatable {
    public let version: Int
    public let mode: CumulusHost
    public let registered, write: Bool
    public let store_token: UUID?
    public let paid_until: String?
    public let account_deletion: Bool
    public let new_accounts: Bool?
}

public struct SyncSession: Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let token: String
    let refresh: String
    public let owner: UUID
    public let expires: Date
    public let endpoint: SyncEndpoint
    public var description: String { "<Cumulus session>" }
    public var debugDescription: String { description }
    func matches(_ endpoint: SyncEndpoint) -> Bool {
        guard endpoint == self.endpoint, let body = SyncEndpoint.claims(token),
            let sub = body["sub"] as? String, UUID(uuidString: sub) == owner,
            let id = body["session_id"] as? String, UUID(uuidString: id) != nil,
            body["role"] as? String == "authenticated", body["is_anonymous"] as? Bool == false,
            body["aud"] as? String == "authenticated"
        else { return false }
        return true
    }
}

public struct SyncCursor: Codable, Sendable, Equatable {
    public let owner: UUID
    public let workspace: UUID
    public let revision: Int
    public let edit: UUID
    public init(owner: UUID, workspace: UUID, revision: Int, edit: UUID) {
        self.owner = owner
        self.workspace = workspace
        self.revision = revision
        self.edit = edit
    }
    func header(_ endpoint: SyncEndpoint) throws -> Data {
        guard (1...9_007_199_254_740_991).contains(revision) else { throw CumulusIssue.invalid }
        return Data(
            ["CM1", endpoint.origin, owner.uuidString, workspace.uuidString, String(revision), edit.uuidString]
                .joined(separator: "\n").utf8)
    }
}

public struct SealedWorkspace: Codable, Sendable {
    public let owner_id, workspace_id: UUID
    public let revision: Int
    public let edit_id: UUID
    public let sealed: String
    public var cursor: SyncCursor {
        SyncCursor(owner: owner_id, workspace: workspace_id, revision: revision, edit: edit_id)
    }

    public static func seal(
        _ document: CumulusDocument, key: RecoveryKey, endpoint: SyncEndpoint, cursor: SyncCursor
    ) throws -> Self {
        let clear = try document.exportJSON()
        guard let cipher = try AES.GCM.seal(clear, using: key.raw, authenticating: cursor.header(endpoint)).combined
        else { throw CumulusIssue.invalid }
        return Self(
            owner_id: cursor.owner, workspace_id: cursor.workspace, revision: cursor.revision,
            edit_id: cursor.edit, sealed: "CM1." + cipher.base64EncodedString())
    }
    public func open(key: RecoveryKey, endpoint: SyncEndpoint, owner: UUID, floor: SyncCursor?) throws
        -> CumulusDocument
    {
        guard owner_id == owner else { throw CumulusIssue.account }
        if let floor {
            guard owner == floor.owner, floor.workspace == workspace_id,
                revision > floor.revision || cursor == floor
            else { throw CumulusIssue.stale }
        }
        guard sealed.hasPrefix("CM1."), sealed.utf8.count <= 8_388_608,
            let cipher = Data(base64Encoded: String(sealed.dropFirst(4))),
            let data = try? AES.GCM.open(
                .init(combined: cipher), using: key.raw, authenticating: cursor.header(endpoint))
        else {
            throw CumulusIssue.wrongKey
        }
        return try CumulusDocument.fromJSON(data)
    }
}

/// A real Supabase Auth + REST client. Every operation is scoped to one origin,
/// one owner and, for writes, the last acknowledged workspace revision.
public struct CumulusAPI: Sendable {
    public let endpoint: SyncEndpoint
    var wire: Wire
    public init(_ endpoint: SyncEndpoint) {
        self.endpoint = endpoint
        wire = .cloud(endpoint)
    }
    private let root = "/rest/v1/"
    private let table = "/rest/v1/cumulus_workspaces"

    private func call(
        _ path: String, _ method: String = "GET", session: SyncSession? = nil,
        json: [String: Any]? = nil, returning: Bool = false, limit: Int = 65_536
    ) async throws -> Wire.Result {
        guard path.hasPrefix("/auth/v1/") || path.hasPrefix(root) || path == "/functions/v1/cumulus-billing",
            let url = URL(string: endpoint.origin + path), url.host == endpoint.host
        else { throw CumulusIssue.endpoint }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpShouldHandleCookies = false
        request.httpMethod = method
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(endpoint.publishable, forHTTPHeaderField: "apikey")
        if let session {
            guard session.matches(endpoint) else { throw CumulusIssue.account }
            request.setValue("Bearer " + session.token, forHTTPHeaderField: "Authorization")
        }
        if returning { request.setValue("return=representation", forHTTPHeaderField: "Prefer") }
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json, options: .withoutEscapingSlashes)
        }
        let result: Wire.Result
        do { result = try await wire.send(request, limit) } catch is CancellationError {
            throw CancellationError()
        } catch { throw CumulusIssue.offline }
        switch result.code {
        case 200...299: return result
        case 429: throw CumulusIssue.throttled
        case 409: throw CumulusIssue.conflict
        case 413: throw CumulusIssue.tooLarge
        case 401: throw CumulusIssue.expired
        case 403: throw CumulusIssue.noAccess
        case 404: throw CumulusIssue.incompatible
        case 400 where path.hasPrefix("/auth/"), 422 where path.hasPrefix("/auth/"):
            throw path.contains("refresh") ? CumulusIssue.expired : CumulusIssue.code
        default: throw CumulusIssue.unavailable
        }
    }
    private func checked(_ value: CumulusAccess) throws -> CumulusAccess {
        guard value.version == 1, value.mode == endpoint.mode else { throw CumulusIssue.incompatible }
        return value
    }
    public func status(_ session: SyncSession? = nil) async throws -> CumulusAccess {
        let reply = try await call(root + "rpc/cumulus_status", "POST", session: session, json: [:])
        guard let decoded = try? JSONDecoder().decode(CumulusAccess.self, from: reply.data) else {
            throw CumulusIssue.incompatible
        }
        let status = try checked(decoded)
        if session != nil && !status.registered { throw CumulusIssue.expired }
        return status
    }
    private func email(_ input: String) throws -> String {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard s.utf8.count <= 254, s.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+\z"#, options: .regularExpression) != nil,
            !s.unicodeScalars.contains(where: {
                $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)
            })
        else { throw CumulusIssue.email }
        return s
    }
    public func requestCode(_ address: String) async throws {
        let address = try email(address)
        let state = try await status()
        let create = state.new_accounts ?? (endpoint.mode == .selfHosted)
        _ = try await call("/auth/v1/otp", "POST", json: ["email": address, "create_user": create])
    }
    private struct Tokens: Decodable {
        let access_token, refresh_token: String
        let expires_in: Int
        let user: User
    }
    private struct User: Decodable {
        let id: UUID
        let email: String?
        let email_confirmed_at: String?
    }
    private func session(_ data: Data, email: String? = nil, owner: UUID? = nil) async throws -> SyncSession {
        guard let t = try? JSONDecoder().decode(Tokens.self, from: data),
            (30...86_400).contains(t.expires_in), (8...4096).contains(t.refresh_token.utf8.count),
            !t.refresh_token.contains("\n"), owner == nil || owner == t.user.id
        else { throw CumulusIssue.credential }
        let next = SyncSession(
            token: t.access_token, refresh: t.refresh_token, owner: t.user.id,
            expires: Date().addingTimeInterval(Double(t.expires_in)), endpoint: endpoint)
        guard next.matches(endpoint) else { throw CumulusIssue.credential }
        do {
            let reply = try await call("/auth/v1/user", session: next)
            guard let u = try? JSONDecoder().decode(User.self, from: reply.data),
                u.id == t.user.id, u.email_confirmed_at != nil, email == nil || email == u.email?.lowercased()
            else { throw CumulusIssue.account }
            return next
        } catch {
            // A pasted link can belong to a different address. Never retain that session.
            if email != nil { try? await signOut(next) }
            throw error
        }
    }
    /// Extract only the one-time token. Never visit, forward or persist a pasted URL.
    func verificationPayload(_ address: String, code: String) throws -> [String: String] {
        guard code.utf8.count <= 3072 else { throw CumulusIssue.code }
        let value = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.range(of: #"^[0-9]{6,10}\z"#, options: .regularExpression) != nil {
            return ["type": "email", "email": address, "token": value]
        }
        guard endpoint.mode == .selfHosted, endpoint.origin.hasPrefix("https://"),
            value.hasPrefix(endpoint.origin + "/auth/v1/verify?"),
            value.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
            !value.contains("\\"), !value.contains("#"),
            let url = URLComponents(string: value, encodingInvalidCharacters: false),
            let items = url.queryItems, (2...3).contains(items.count)
        else { throw CumulusIssue.code }
        var fields: [String: String] = [:]
        for item in items {
            guard ["token", "type", "redirect_to"].contains(item.name), fields[item.name] == nil,
                let text = item.value else { throw CumulusIssue.code }
            fields[item.name] = text
        }
        guard let kind = fields["type"], ["signup", "magiclink", "email"].contains(kind),
            let hash = fields["token"],
            hash.range(of: #"^[A-Za-z0-9_-]{32,160}\z"#, options: .regularExpression) != nil
        else { throw CumulusIssue.code }
        return ["type": "email", "token_hash": hash]
    }
    public func verify(_ address: String, code: String) async throws -> SyncSession {
        let address = try email(address)
        let payload = try verificationPayload(address, code: code)
        let r = try await call("/auth/v1/verify", "POST", json: payload)
        let next = try await session(r.data, email: address)
        do {
            let result = try await call(root + "rpc/cumulus_enroll", "POST", session: next, json: [:])
            guard let access = try? JSONDecoder().decode(CumulusAccess.self, from: result.data),
                try checked(access).registered
            else { throw CumulusIssue.noAccess }
            return next
        } catch {
            try? await signOut(next)
            throw error
        }
    }
    public func renew(_ current: SyncSession, now: Date = Date()) async throws -> SyncSession {
        guard current.matches(endpoint) else { throw CumulusIssue.account }
        guard current.expires.timeIntervalSince(now) <= 90 else { return current }
        let result = try await call(
            "/auth/v1/token?grant_type=refresh_token", "POST", json: ["refresh_token": current.refresh])
        return try await session(result.data, owner: current.owner)
    }
    public func signOut(_ session: SyncSession) async throws {
        _ = try await call("/auth/v1/logout?scope=local", "POST", session: session)
    }
    public func close(_ session: SyncSession) async throws {
        let result = try await call(
            root + "rpc/cumulus_close_account", "POST", session: session,
            json: ["confirmation": session.owner.uuidString])
        guard (try? JSONDecoder().decode([String: Bool].self, from: result.data))?["deleted"] == true else {
            throw CumulusIssue.noAccess
        }
    }
    private func filter(_ session: SyncSession) -> String {
        "?owner_id=eq." + session.owner.uuidString.lowercased()
    }
    private func exact(_ session: SyncSession, _ prior: SyncCursor) throws -> String {
        guard session.owner == prior.owner, (1...9_007_199_254_740_991).contains(prior.revision) else {
            throw CumulusIssue.account
        }
        return filter(session) + "&workspace_id=eq." + prior.workspace.uuidString
            + "&revision=eq.\(prior.revision)&edit_id=eq." + prior.edit.uuidString
    }
    /// A matching revision is never a substitute for an actual document on
    /// first use, recovery, conflict handling or acknowledgement of a write.
    enum Observation: Sendable {
        case unchanged(SyncCursor)
        case snapshot(SealedWorkspace?)

        var cursor: SyncCursor? {
            switch self {
            case .unchanged(let known): return known
            case .snapshot(let row): return row?.cursor
            }
        }
        var document: SealedWorkspace? {
            if case .snapshot(let row) = self { return row }
            return nil
        }
    }

    static func sameVersion(_ bytes: Data, as prior: SyncCursor) throws -> Bool {
        struct Metadata: Decodable {
            let owner_id, workspace_id, edit_id: UUID
            let revision: Int
        }
        guard bytes.count <= 2048,
            let rows = try? JSONDecoder().decode([Metadata].self, from: bytes), rows.count <= 1
        else { throw CumulusIssue.invalid }
        guard let row = rows.first else { return false }
        guard row.owner_id == prior.owner else { throw CumulusIssue.account }
        guard (1...9_007_199_254_740_991).contains(row.revision) else { throw CumulusIssue.invalid }
        return row.workspace_id == prior.workspace && row.revision == prior.revision && row.edit_id == prior.edit
    }

    private func unchanged(_ current: SyncSession, since prior: SyncCursor) async throws -> Bool {
        guard current.owner == prior.owner else { throw CumulusIssue.account }
        let route = table + filter(current) + "&select=owner_id,workspace_id,revision,edit_id"
        do {
            let result = try await call(route, session: current, limit: 2048)
            return try Self.sameVersion(result.data, as: prior)
        } catch CumulusIssue.incompatible where endpoint.mode == .managed {
            // Previous managed gateways return 404 for this exact projection.
            // Fall back to the original owner-filtered read. Never retry auth errors.
            return false
        }
    }

    func observe(_ current: SyncSession, after prior: SyncCursor?) async throws -> (CumulusAccess, Observation) {
        let rights = try await status(current)
        if let prior, try await unchanged(current, since: prior) {
            return (rights, .unchanged(prior))
        }
        let result = try await call(table + filter(current), session: current, limit: 8_400_000)
        guard let rows = try? JSONDecoder().decode([SealedWorkspace].self, from: result.data),
            rows.count <= 1, rows.allSatisfy({ $0.owner_id == current.owner })
        else { throw CumulusIssue.account }
        return (rights, .snapshot(rows.first))
    }

    public func read(_ current: SyncSession) async throws -> SealedWorkspace? {
        let (_, observation) = try await observe(current, after: nil)
        return observation.document
    }
    public func write(
        _ data: CumulusDocument, key: RecoveryKey, session: SyncSession,
        after prior: SyncCursor?, edit: UUID = UUID(), creating workspace: UUID = UUID()
    ) async throws -> SealedWorkspace {
        guard session.matches(endpoint), prior == nil || prior?.owner == session.owner,
            (prior?.revision ?? 0) < 9_007_199_254_740_991
        else { throw CumulusIssue.account }
        let next = SyncCursor(
            owner: session.owner, workspace: prior?.workspace ?? workspace,
            revision: (prior?.revision ?? 0) + 1, edit: edit)
        let row = try SealedWorkspace.seal(data, key: key, endpoint: endpoint, cursor: next)
        var body: [String: Any] = ["edit_id": edit.uuidString, "sealed": row.sealed]
        let route: String
        if let prior {
            route = try table + exact(session, prior)
            body["revision"] = next.revision
        } else {
            route = table
            body["workspace_id"] = next.workspace.uuidString
        }
        let response = try await call(
            route, prior == nil ? "POST" : "PATCH", session: session, json: body, returning: true, limit: 8_400_000)
        guard let rows = try? JSONDecoder().decode([SealedWorkspace].self, from: response.data), rows.count == 1,
            let stored = rows.first, stored.cursor == next, stored.sealed == row.sealed
        else { throw CumulusIssue.conflict }
        return stored
    }
    public func erase(_ current: SyncSession, matching prior: SyncCursor) async throws {
        let result = try await call(
            table + exact(current, prior) + "&select=owner_id,edit_id", "DELETE", session: current, returning: true)
        struct Deletion: Decodable { let owner_id, edit_id: UUID }
        guard let rows = try? JSONDecoder().decode([Deletion].self, from: result.data), rows.count == 1,
            rows[0].owner_id == prior.owner, rows[0].edit_id == prior.edit
        else { throw CumulusIssue.conflict }
    }
    public func verifyPurchase(_ signedTransaction: String, using session: SyncSession) async throws
        -> CumulusAccess
    {
        guard endpoint.mode == .managed, session.matches(endpoint),
            signedTransaction.utf8.count < 48_000,
            signedTransaction.range(
                of: #"^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\z"#, options: .regularExpression) != nil
        else { throw CumulusIssue.receipt }
        _ = try await call(
            "/functions/v1/cumulus-billing", "POST", session: session,
            json: ["signedTransaction": signedTransaction])
        return try await status(session)
    }
}
