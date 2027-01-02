import Foundation
import XCTest

@testable import KonturCore

final class CumulusLoginLinkTests: XCTestCase, @unchecked Sendable {
    private let origin = "https://sync.example.invalid"
    private let email = "owner@example.invalid"
    private let token = String(repeating: "abc0123", count: 8)
    private func api(_ mode: CumulusHost = .selfHosted) throws -> CumulusAPI {
        CumulusAPI(try SyncEndpoint(url: origin, publishable: "sb_publishable_" + String(repeating: "t", count: 16), mode: mode))
    }

    func testWrongAccountGetsLocalSignOutBeforeEnrollment() async throws {
        actor Calls {
            private(set) var paths: [String] = []
            func append(_ path: String) { paths.append(path) }
        }
        let owner = UUID().uuidString
        let claims = try JSONSerialization.data(withJSONObject: [
            "sub": owner, "role": "authenticated", "aud": "authenticated",
            "session_id": UUID().uuidString, "is_anonymous": false,
        ]).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let bearer = "fixture." + claims + ".test"
        let user = ["id": owner, "email": "other@example.invalid", "email_confirmed_at": "2026-01-01"]
        let calls = Calls()
        var client = try api()
        let server = origin
        let hash = token
        client.wire = Wire { request, _ in
            let url = try XCTUnwrap(request.url)
            XCTAssertTrue(url.absoluteString.hasPrefix(server + "/auth/v1/"))
            await calls.append(url.path)
            switch url.path {
            case "/auth/v1/verify":
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertNil(url.query)
                let payload = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
                XCTAssertEqual(payload, ["token_hash": hash, "type": "email"])
                let response = try JSONSerialization.data(withJSONObject: [
                    "access_token": bearer, "refresh_token": "fixtureonly", "expires_in": 3600, "user": user,
                ])
                return .init(code: 200, data: response)
            case "/auth/v1/user":
                return .init(code: 200, data: try JSONSerialization.data(withJSONObject: user))
            case "/auth/v1/logout":
                XCTAssertEqual(url.query, "scope=local")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer " + bearer)
                return .init(code: 204, data: Data())
            default:
                XCTFail("Unintended request")
                return .init(code: 403, data: Data())
            }
        }
        let link = origin + "/auth/v1/verify?token=" + token + "&type=magiclink&redirect_to=https://other.invalid"
        do {
            _ = try await client.verify(email, code: link)
            XCTFail("An unrelated account was accepted")
        } catch { XCTAssertEqual(error as? CumulusIssue, .account) }
        let paths = await calls.paths
        XCTAssertEqual(paths, ["/auth/v1/verify", "/auth/v1/user", "/auth/v1/logout"])
    }

    func testCodesUnaffected() throws {
        for mode in [CumulusHost.selfHosted, .managed] {
            let client = try api(mode)
            XCTAssertEqual(try client.verificationPayload(email, code: " 004501\n"),
                           ["type": "email", "token": "004501", "email": email])
            for bad in ["12345", "12345678901", "1234.5", "１２３４５６", ""] {
                XCTAssertThrowsError(try client.verificationPayload(email, code: bad))
            }
        }
    }

    func testOnlyBoundHashSent() throws {
        let client = try api()
        let managed = try api(.managed)
        for kind in ["magiclink", "signup", "email"] {
            let link = origin + "/auth/v1/verify?token=" + token + "&type=" + kind
            for suffix in ["", "&redirect_to=https%3A%2F%2Fother.invalid%2Fpath%3Fa%3Db"] {
                XCTAssertEqual(try client.verificationPayload(email, code: "\n" + link + suffix),
                               ["type": "email", "token_hash": token])
                XCTAssertThrowsError(try managed.verificationPayload(email, code: link + suffix))
            }
        }
    }

    func testRejectsForeignAndAmbiguousLinks() throws {
        let client = try api()
        let path = "/auth/v1/verify?token=" + token + "&type=magiclink"
        let link = origin + path
        for bad in ["http://sync.example.invalid" + path, "https://other.invalid" + path,
            origin + ".other.invalid" + path, origin + "@other.invalid" + path,
            origin + ":1234" + path, "https://me@sync.example.invalid" + path,
            origin + "/test/.." + path, origin + "/auth/v1/%76erify?token=" + token + "&type=email",
            link + "&type=signup", link + "&%74oken=" + token, link + "&x=1",
            link + "#access_token=test", link + "&redirect_to=a&redirect_to=b", link + "\nabc",
            link + "&redirect_to=" + String(repeating: "x", count: 3200),
            link.replacingOccurrences(of: token, with: "ab"), link.replacingOccurrences(of: token, with: token + "%00"),
            link.replacingOccurrences(of: "magiclink", with: "recovery"),
            link.replacingOccurrences(of: "magiclink", with: "email_change"),
            link.replacingOccurrences(of: "magiclink", with: "invite")] {
            XCTAssertThrowsError(try client.verificationPayload(email, code: bad)) { XCTAssertEqual($0 as? CumulusIssue, .code) }
        }
    }
}
