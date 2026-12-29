import CryptoKit
import XCTest

@testable import KonturCore

private actor MockProject {
    let id = "00000000-0000-4000-8000-000000000001"
    let address = "owner@example.invalid"
    let project = String(repeating: "a", count: 20)
    var row = PrivateStore.Row(
        owner_id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, revision: 0, sealed: nil)
    var requests = [String]()
    func reply(_ request: URLRequest, limit: Int) throws -> Wire.Result {
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(limit, 65536)
        XCTAssertFalse(request.httpShouldHandleCookies)
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, project + ".supabase.co")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
        XCTAssertFalse(url.absoluteString.contains("@"))
        let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data("{}".utf8)) as! Payload
        func json(_ value: Payload) throws -> Wire.Result {
            .init(code: 200, data: try JSONSerialization.data(withJSONObject: value))
        }
        requests.append(url.path)
        switch url.path {
        case "/auth/v1/otp":
            XCTAssertEqual(body["create_user"] as? Bool, false)
            XCTAssertEqual(body["email"] as? String, address)
            return try json([:])
        case "/auth/v1/verify":
            XCTAssertEqual(body["type"] as? String, "email")
            guard body["token"] as? String == "123456" else { return .init(code: 400, data: Data()) }
            let claims: Payload = [
                "iss": "https://" + project + ".supabase.co/auth/v1", "sub": id,
                "exp": Int(Date().timeIntervalSince1970) + 500, "role": "authenticated", "is_anonymous": false,
            ]
            let middle = try JSONSerialization.data(withJSONObject: claims).base64EncodedString()
                .replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "+", with: "-")
            return try json(["access_token": "test." + middle + ".local", "refresh_token": "discard"])
        case "/auth/v1/user":
            XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer test.") == true)
            return try json([
                "id": id, "email": address, "email_confirmed_at": "2026-01-02T00:00:00Z", "is_anonymous": false,
            ])
        case "/rest/v1/kontur_snapshots":
            if request.httpMethod == "PATCH" {
                XCTAssertEqual(Set(body.keys), ["revision", "sealed"])
                guard url.query?.hasSuffix("revision=eq.\(row.revision)") == true,
                    body["revision"] as? Int == row.revision + 1
                else { return .init(code: 200, data: Data("[]".utf8)) }
                row = .init(owner_id: row.owner_id, revision: row.revision + 1, sealed: body["sealed"] as? String)
            }
            return .init(code: 200, data: try JSONEncoder().encode([row]))
        case "/auth/v1/logout":
            XCTAssertEqual(url.query, "scope=local")
            return .init(code: 204, data: Data())
        default:
            XCTFail()
            throw CloudIssue.project
        }
    }
}
final class CloudTests: XCTestCase, @unchecked Sendable {
    let key = "sb_publishable_" + String(repeating: "z", count: 30)
    let ref = String(repeating: "a", count: 20)
    func testAllowlist() throws {
        for project in [
            "https://supabase.com", "https://" + ref + ".supabase.co.evil.invalid",
            "http://" + ref + ".supabase.co", "https://" + ref + ".supabase.co/api",
            "https://" + ref + ".supabase.co?code=x",
            "https://other@" + ref + ".supabase.co", ref + "\nX",
        ] {
            XCTAssertThrowsError(try CloudProject(project: project, publishable: key))
        }
        XCTAssertThrowsError(try CloudProject(project: ref, publishable: "sb_secret_placeholder"))
        XCTAssertThrowsError(try CloudProject(project: ref, publishable: key).request("admin/users"))
    }
    func testCodeToEncryptedReadback() async throws {
        let peer = MockProject()
        var client = try CloudProject(project: "https://" + ref + ".supabase.co/", publishable: key)
        client.wire = Wire { try await peer.reply($0, limit: $1) }
        try await client.sendCode(to: peer.address)
        do {
            _ = try await client.verify("333333", email: peer.address)
            XCTFail()
        } catch CloudIssue.verify {}
        do {
            _ = try await client.verify("123456", email: "other@example.invalid")
            XCTFail()
        } catch CloudIssue.owner {}
        let session = try await client.verify("123456", email: peer.address)
        let key = SymmetricKey(size: .bits256)
        let store = try session.store(key: key)
        let initial = try await store.read(minimumRevision: 0)
        XCTAssertEqual(initial.revision, 0)
        let report = Checkpoint(data: Rollup(.demo()), goal: Goal())
        let write = try await store.replace(report, after: 0)
        let check = try await store.read(minimumRevision: 1)
        XCTAssertEqual(write.snapshot?.data, report.data)
        XCTAssertEqual(check.snapshot?.goal, report.goal)
        do {
            _ = try await store.replace(report, after: 0)
            XCTFail()
        } catch CheckpointIssue.conflict {}
        do {
            _ = try await store.read(minimumRevision: 2)
            XCTFail()
        } catch CheckpointIssue.conflict {}
        let phone = Pairing()
        XCTAssertEqual(try Pairing.recipient(phone.request), phone.fingerprint)
        XCTAssertThrowsError(try Pairing.recipient("K1.abc"))
        let reply = try Pairing.seal(for: phone.request, session: session, key: key, revision: 1)
        XCTAssertFalse(reply.packet.contains(session.project.publishable))
        XCTAssertThrowsError(try Pairing().open(reply.packet))
        XCTAssertThrowsError(try phone.open(reply.packet, now: .now.advanced(by: .seconds(301))))
        XCTAssertThrowsError(try phone.open(String(reply.packet.dropLast(3)) + "xxx"))
        let offer = try phone.open(reply.packet)
        XCTAssertEqual(offer.fingerprint, reply.fingerprint)
        var link = offer.link
        let onPhone = try await link.read(session)
        XCTAssertEqual(onPhone.snapshot?.data, report.data)
        let erased = try await store.replace(nil, after: 1)
        XCTAssertNil(erased.snapshot)
        XCTAssertEqual(erased.revision, 2)
        let empty = try await link.read(session)
        XCTAssertNil(empty.snapshot)
        XCTAssertEqual(link.revision, 2)
        try await session.end()
    }
}
