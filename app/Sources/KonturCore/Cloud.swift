import CryptoKit
import Foundation

public enum CloudIssue: String, LocalizedError {
    case project = "Gib die 20-stellige Projekt-ID oder die Projekt-URL und einen Publishable Key ein."
    case address = "Bitte die E-Mail-Adresse des Projektmitglieds eingeben."
    case send = "Code konnte nicht versendet werden. Prüfe die E-Mail-Vorlage, dein Projekt und den Teamzugang."
    case limit = "Das Versandlimit ist erreicht. Bitte später erneut versuchen."
    case verify = "Der Einmalcode ist ungültig oder abgelaufen."
    case owner = "Das bestätigte Konto passt nicht zu dieser Anmeldung."
    case snapshot = "Auswertung nicht lesbar. Prüfe Einrichtung, Schlüsselbund und Zugriffsrechte."
    case stale = "Der Stand wurde geändert oder ist älter als die letzte bekannte Version. Bitte erneut lesen."
    case setup = "Diese Installation enthält keine Einrichtungsvorlage. Öffne die vollständige Cumulus-App."
    public var errorDescription: String? { rawValue }
}

/// The only administrator action is copying the included SQL to the owner's own
/// dashboard. No privileged key, SQL endpoint or project creation exists in the client.
public struct CloudProject: Sendable {
    public let reference: String
    public let publishable: String
    var wire = Wire.direct
    public init(project: String, publishable: String) throws {
        let input = project.trimmingCharacters(in: .whitespacesAndNewlines)
        var ref = input
        if let url = URL(string: input), let host = url.host, url.scheme == "https",
            host.hasSuffix(".supabase.co"), url.user == nil, url.password == nil, url.port == nil,
            ["", "/"].contains(url.path), url.query == nil, url.fragment == nil
        {
            ref = String(host.dropLast(".supabase.co".count))
        }
        let key = publishable.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ref.range(of: #"^[a-z0-9]{20}\z"#, options: .regularExpression) != nil,
            key.range(of: #"^sb_publishable_[A-Za-z0-9_-]{10,130}\z"#, options: .regularExpression) != nil
        else { throw CloudIssue.project }
        self.reference = ref
        self.publishable = key
    }
    func request(_ path: String, packet: [String: Any]? = nil, token: String? = nil) throws -> URLRequest {
        guard ["otp", "verify", "user", "logout?scope=local"].contains(path),
            let url = URL(string: "https://\(reference).supabase.co/auth/v1/" + path)
        else { throw CloudIssue.project }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        r.setValue(publishable, forHTTPHeaderField: "apikey")
        r.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        r.httpShouldHandleCookies = false
        r.httpMethod = path == "user" ? "GET" : "POST"
        if let token {
            guard token.utf8.count <= 16384,
                token.range(of: #"^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\z"#, options: .regularExpression)
                    != nil
            else { throw CloudIssue.owner }
            r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        if let packet {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: packet)
        }
        return r
    }
    private func email(_ value: String) throws -> String {
        let address = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard address.utf8.count <= 254,
            address.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+\z"#, options: .regularExpression) != nil,
            !address.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { throw CloudIssue.address }
        return address
    }
    public func sendCode(to input: String, createOwner: Bool = false) async throws {
        let address = try email(input)
        let r = try request("otp", packet: ["email": address, "create_user": createOwner])
        let reply = try await wire.send(r, 65536)
        if reply.code == 429 { throw CloudIssue.limit }
        guard (200...299).contains(reply.code) else { throw CloudIssue.send }
    }

    public func verify(_ code: String, email input: String) async throws -> CloudSession {
        let address = try email(input)
        let value = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.range(of: #"^[0-9]{6,10}\z"#, options: .regularExpression) != nil else { throw CloudIssue.verify }
        let r = try request("verify", packet: ["type": "email", "email": address, "token": value])
        let response = try await wire.send(r, 65536)
        struct Login: Decodable { let access_token: String }
        guard response.code == 200, let auth = try? JSONDecoder().decode(Login.self, from: response.data)
        else { throw CloudIssue.verify }
        let user = try await wire.send(request("user", token: auth.access_token), 65536)
        struct Identity: Decodable {
            let id: UUID, email: String, email_confirmed_at: String, is_anonymous: Bool
        }
        guard user.code == 200, let profile = try? JSONDecoder().decode(Identity.self, from: user.data),
            !profile.is_anonymous, profile.email.lowercased() == address, !profile.email_confirmed_at.isEmpty
        else { throw CloudIssue.owner }
        let result = CloudSession(project: self, owner: profile.id, token: auth.access_token)
        // Check issuer, subject, expiry and audience role before asking the keychain.
        _ = try result.store(key: SymmetricKey(size: .bits256))
        return result
    }

    public static func ownerSetup(base: String) throws -> String {
        guard let end = base.range(of: "commit;", options: .backwards),
            base[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            base.contains("create table public.kontur_snapshots (")
        else { throw CloudIssue.setup }
        return String(base[..<end.lowerBound]) + """
            -- Run only in a fresh, personal project after verifying the sole Auth user.
            do $enroll$
            declare
              target uuid;
            begin
              if (select count(*) from auth.users) <> 1 then
                raise exception 'Kontur requires exactly one Auth account in this personal project';
              end if;
              select id into strict target from auth.users
              where email_confirmed_at is not null and is_anonymous is false;
              insert into public.kontur_snapshots(owner_id) values(target);
            end;
            $enroll$;
            commit;
            """
    }
}

public struct CloudSession: Sendable {
    public let project: CloudProject
    public let owner: UUID
    fileprivate let token: String
    public var purpose: String { "snapshot-" + Importer.digest([project.reference, owner.uuidString]) }
    public func store(key: SymmetricKey) throws -> PrivateStore {
        var store = try PrivateStore(
            project: project.reference, owner: owner, key: key, publishable: project.publishable, userSession: token)
        store.wire = project.wire
        return store
    }
    public func end() async throws {
        let reply = try await project.wire.send(project.request("logout?scope=local", token: token), 65536)
        guard (200...299).contains(reply.code) else { throw CloudIssue.verify }
    }
}
