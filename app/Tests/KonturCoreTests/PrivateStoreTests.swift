import CryptoKit
import XCTest

@testable import KonturCore

final class PrivateStoreTests: XCTestCase {
    private let owner = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    private let ref = String(repeating: "x", count: 20)
    private let example = Checkpoint(data: Rollup(.demo(ending: "2025-06")), goal: Goal())
    private let key = SymmetricKey(size: .bits256)
    private func make(_ role: String = "authenticated", project: String? = nil) throws -> PrivateStore {
        let claims: [String: Any] = [
            "sub": owner.uuidString.lowercased(), "iss": "https://" + ref + ".supabase.co/auth/v1", "role": role,
            "exp": Int(Date().timeIntervalSince1970) + 60, "is_anonymous": false,
        ]
        let encoded = try JSONSerialization.data(withJSONObject: claims).base64EncodedString().replacingOccurrences(
            of: "=", with: ""
        ).replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        // Syntactic input for request-building tests. Never transmitted.
        return try PrivateStore(
            project: project ?? ref, owner: owner, key: key,
            publishable: "sb_publishable_" + String(repeating: "x", count: 24),
            userSession: "test." + encoded + ".unsigned")
    }
    func testPreflightAndRedaction() throws {
        XCTAssertThrowsError(try make("service_role"))
        XCTAssertThrowsError(try make(project: String(repeating: "y", count: 20)))
        let store = try make()
        let read = try store.request()
        XCTAssertEqual(read.httpMethod, "GET")
        XCTAssertEqual(read.url?.host, ref + ".supabase.co")
        let r = try store.request(previous: 0, snapshot: example)
        XCTAssertEqual(r.httpMethod, "PATCH")
        XCTAssertFalse(r.url!.absoluteString.contains(owner.uuidString))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as? [String: Any])
        XCTAssertEqual(Set(body.keys), ["revision", "sealed"])
        XCTAssertEqual(body["revision"] as? Int, 1)
        XCTAssertEqual((body["sealed"] as? String)?.count, 43728)
        let erase = try store.request(previous: 1)
        let payload = try JSONSerialization.jsonObject(with: erase.httpBody!) as! [String: Any]
        XCTAssertTrue(payload["sealed"] is NSNull)
        XCTAssertThrowsError(try store.parse(Data("[]".utf8), expected: 1, floor: 0))
    }
    func testReadResponseAndReplayFloor() throws {
        let store = try make()
        let sealed = try example.seal(key: key, for: Slot(project: ref, owner: owner, revision: 1))
        let row = PrivateStore.Row(owner_id: owner, revision: 1, sealed: sealed)
        let d = try JSONEncoder().encode([row])
        let back = try store.parse(d, expected: 1, floor: 0)
        XCTAssertEqual(back.snapshot?.data.categories, example.data.categories)
        XCTAssertThrowsError(try store.parse(d, expected: 2, floor: 1))
        XCTAssertThrowsError(try store.parse(d, expected: nil, floor: 2))
        XCTAssertThrowsError(try store.parse(JSONEncoder().encode([row, row]), expected: nil, floor: 0))
        XCTAssertThrowsError(
            try store.parse(
                JSONEncoder().encode([PrivateStore.Row(owner_id: UUID(), revision: 1, sealed: sealed)]),
                expected: nil, floor: 0))
    }

    func testLocalPostgresEncryptedRoundTrip() throws {
        guard ProcessInfo.processInfo.environment["KONTUR_SQL_TEST"] == "1" else {
            throw XCTSkip("Use scripts/verify.sh for the offline Postgres integration")
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let migrations = root.appendingPathComponent("supabase/migrations")
        let sql = try XCTUnwrap(
            FileManager.default.contentsOfDirectory(at: migrations, includingPropertiesForKeys: nil).first {
                $0.lastPathComponent.hasSuffix("_kontur_snapshots.sql")
            })
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let read = file.appendingPathExtension("read")
        defer {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: read)
        }
        let setup = file.appendingPathExtension("sql")
        defer { try? FileManager.default.removeItem(at: setup) }
        try CloudProject.ownerSetup(base: String(contentsOf: sql, encoding: .utf8)).write(
            to: setup, atomically: true, encoding: .utf8)
        let slot = try Slot(project: ref, owner: owner, revision: 1)
        try example.seal(key: key, for: slot).write(to: file, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [
            "node", root.appendingPathComponent(".build/client/rls-check.mjs").path, sql.path, file.path, read.path,
            setup.path,
        ]
        process.environment = ["PATH": ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"]
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let checkpoint = try Checkpoint.open(String(contentsOf: read, encoding: .utf8), key: key, for: slot)
        XCTAssertEqual(checkpoint.data.plan(checkpoint.goal), example.data.plan(example.goal))
    }
}
