import Foundation
import XCTest

@testable import KonturCore

final class CumulusTransferTests: XCTestCase, @unchecked Sendable {
    private func example() throws -> CumulusDocument {
        var data = try CumulusDocument.empty(name: "Synthetic")
        let id = try XCTUnwrap(data.notebook.portfolio.accounts.first?.id)
        try data.addEntry(
            account: id, day: "2026-05-07", name: "Example Coffee", amount: -515, kind: .purchase, category: .coffee
        )
        try data.addEntry(
            account: id, day: "2026-05-08", name: "Sample Income", amount: 86501, kind: .income, category: .other)
        data.notebook.goal = Goal(target: 7600)
        return data
    }
    private var key: String { "sb_publishable_" + String(repeating: "a", count: 21) }

    func testVersionProbeMatchesOnlyAnExactAcknowledgedEdit() throws {
        let cursor = SyncCursor(owner: UUID(), workspace: UUID(), revision: 3, edit: UUID())
        let row: [String: Any] = [
            "owner_id": cursor.owner.uuidString,
            "workspace_id": cursor.workspace.uuidString,
            "revision": cursor.revision,
            "edit_id": cursor.edit.uuidString,
        ]
        func check(_ rows: [[String: Any]]) throws -> Bool {
            try CumulusAPI.sameVersion(JSONSerialization.data(withJSONObject: rows), as: cursor)
        }
        XCTAssertTrue(try check([row]))
        XCTAssertFalse(try check([]))
        for (field, replacement) in [
            ("workspace_id", UUID().uuidString as Any),
            ("edit_id", UUID().uuidString as Any), ("revision", 2 as Any), ("revision", 4 as Any),
        ] {
            var changed = row
            changed[field] = replacement
            XCTAssertFalse(try check([changed]))
        }
        var foreign = row
        foreign["owner_id"] = UUID().uuidString
        XCTAssertThrowsError(try check([foreign]))
        XCTAssertThrowsError(try check([row, row]))
        XCTAssertThrowsError(try check([[:]]))
        for revision in [0, -1, 9_007_199_254_740_992] {
            var invalid = row
            invalid["revision"] = revision
            XCTAssertThrowsError(try check([invalid]))
        }
        XCTAssertThrowsError(try CumulusAPI.sameVersion(Data("{}".utf8), as: cursor))
        XCTAssertThrowsError(try CumulusAPI.sameVersion(Data(repeating: 32, count: 2049), as: cursor))
    }

    func testReadFallbackIsRestrictedToOldManagedGateways() async throws {
        actor Calls {
            private(set) var steps: [String] = []
            func record(_ step: String) { steps.append(step) }
        }
        let owner = UUID()
        let known = SyncCursor(owner: owner, workspace: UUID(), revision: 3, edit: UUID())
        let fixture = try JSONSerialization.data(withJSONObject: [
            "sub": owner.uuidString, "role": "authenticated", "aud": "authenticated",
            "session_id": UUID().uuidString, "is_anonymous": false,
        ]).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let scenarios: [(CumulusHost, Int, Bool, CumulusIssue?)] = [
            (.managed, 404, true, nil), (.selfHosted, 404, true, .incompatible),
            (.managed, 401, true, .expired), (.managed, 403, true, .noAccess),
            (.managed, 429, true, .throttled), (.managed, 503, true, .unavailable),
            (.managed, 200, true, .invalid), (.managed, 404, false, .expired),
        ]
        for (mode, code, member, expected) in scenarios {
            let endpoint = try SyncEndpoint(url: "https://sync.example.invalid", publishable: key, mode: mode)
            let session = SyncSession(
                token: "fixture." + fixture + ".fixture", refresh: "", owner: owner,
                expires: .distantFuture, endpoint: endpoint)
            let calls = Calls()
            var api = CumulusAPI(endpoint)
            api.wire = Wire { request, limit in
                let url = try XCTUnwrap(request.url)
                XCTAssertEqual(url.host, endpoint.host)
                XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
                if url.path == "/rest/v1/rpc/cumulus_status" {
                    XCTAssertEqual(request.httpMethod, "POST")
                    await calls.record("rights")
                    let data = try JSONSerialization.data(withJSONObject: [
                        "version": 1, "mode": mode.rawValue, "registered": member,
                        "write": false, "account_deletion": true,
                    ])
                    return .init(code: 200, data: data)
                }
                XCTAssertEqual(url.path, "/rest/v1/cumulus_workspaces")
                XCTAssertEqual(request.httpMethod, "GET")
                let query = "owner_id=eq." + owner.uuidString.lowercased()
                if url.query == query + "&select=owner_id,workspace_id,revision,edit_id" {
                    await calls.record("metadata")
                    XCTAssertEqual(limit, 2048)
                    return .init(code: code, data: Data("{}".utf8))
                }
                XCTAssertEqual(url.query, query)
                await calls.record("full")
                return .init(code: 200, data: Data("[]".utf8))
            }
            do {
                let (permission, response) = try await api.observe(session, after: known)
                XCTAssertNil(expected)
                XCTAssertFalse(permission.write)
                guard case .snapshot(nil) = response else { return XCTFail("Expected a complete read") }
            } catch let error as CumulusIssue {
                XCTAssertEqual(error, expected)
            }
            let steps = await calls.steps
            if !member {
                XCTAssertEqual(steps, ["rights"])
            } else {
                XCTAssertEqual(steps, expected == nil ? ["rights", "metadata", "full"] : ["rights", "metadata"])
            }
        }
    }

    func testCursorActionsDistinguishDeletionConflictsAndLostResponses() throws {
        let owner = UUID()
        let endpoint = try SyncEndpoint(url: "https://sync.example.invalid", publishable: key)
        var device = DeviceWorkspace()
        device.session = SyncSession(
            token: "", refresh: "", owner: owner, expires: .distantFuture, endpoint: endpoint)
        let prior = SyncCursor(owner: owner, workspace: device.workspace, revision: 1, edit: UUID())
        let newer = SyncCursor(owner: owner, workspace: prior.workspace, revision: 2, edit: UUID())
        device.recovery = RecoveryKey().code
        device.cursor = prior
        XCTAssertEqual(try device.action(remote: prior), .current)
        XCTAssertEqual(try device.action(remote: newer), .pull)
        XCTAssertEqual(try device.action(remote: nil), .conflict)
        device.pending = UUID()
        XCTAssertEqual(try device.action(remote: prior), .push)
        XCTAssertEqual(try device.action(remote: newer), .conflict)
        XCTAssertEqual(try device.action(remote: nil), .conflict)
        device.pending = newer.edit
        XCTAssertEqual(try device.action(remote: newer), .acknowledge)
        device.cursor = newer
        XCTAssertThrowsError(try device.action(remote: prior))
        for unexpected in [
            SyncCursor(owner: UUID(), workspace: newer.workspace, revision: 2, edit: newer.edit),
            SyncCursor(owner: owner, workspace: UUID(), revision: 2, edit: newer.edit),
            SyncCursor(owner: owner, workspace: newer.workspace, revision: 2, edit: UUID()),
        ] {
            XCTAssertThrowsError(try device.action(remote: unexpected))
        }
    }

    func testCustomerImportAndBackup() throws {
        let value = try example()
        let secret = RecoveryKey()
        XCTAssertEqual(secret.code.count, 48)
        let archive = try secret.archive(value)
        XCTAssertNil(archive.range(of: Data("Example Coffee".utf8)))
        XCTAssertNotEqual(archive, try secret.archive(value))
        XCTAssertThrowsError(try RecoveryKey().open(archive))
        let copy = try RecoveryKey(code: secret.code).open(archive)
        XCTAssertEqual(try copy.notebook.book.rows, try value.notebook.book.rows)
        XCTAssertEqual(copy.notebook.goal, value.notebook.goal)
        var modified = archive
        modified[21] ^= 1
        XCTAssertThrowsError(try secret.open(modified))
        XCTAssertThrowsError(try RecoveryKey(code: "CMK1-short"))
        XCTAssertThrowsError(try CumulusDocument(Notebook(.demo())).exportJSON())
        XCTAssertEqual(try CumulusDocument.restoreJSON(value.exportJSON()).notebook.portfolio.count, 2)
        var wrong = value
        wrong.note = String(repeating: "x", count: 5000)
        XCTAssertThrowsError(try wrong.exportJSON())
        var mutable = copy
        let first = try XCTUnwrap(try mutable.notebook.book.rows.first)
        try mutable.removeEntry(first.id)
        XCTAssertEqual(mutable.notebook.portfolio.count, 1)
        XCTAssertThrowsError(try mutable.removeEntry(first.id))
        XCTAssertThrowsError(
            try mutable.addEntry(
                account: UUID(), day: "2026-02-30", name: "Invalid day", amount: -1, kind: .purchase,
                category: .coffee))
    }
    func testServerRescueAuthenticatesOriginalContext() throws {
        let sample = try example()
        let secret = RecoveryKey()
        let server = try SyncEndpoint(url: "https://sync.example.invalid", publishable: key)
        let cursor = SyncCursor(owner: UUID(), workspace: UUID(), revision: 13, edit: UUID())
        let row = try SealedWorkspace.seal(sample, key: secret, endpoint: server, cursor: cursor)
        let header = try cursor.header(server)
        let bytes = try XCTUnwrap(Data(base64Encoded: String(row.sealed.dropFirst(4))))
        var length = UInt32(header.count).bigEndian
        var file = Data("CMRESC01".utf8)
        file.append(withUnsafeBytes(of: &length) { Data($0) })
        file.append(header)
        file.append(bytes)
        let copy = try secret.open(file)
        XCTAssertEqual(try copy.notebook.book.rows, try sample.notebook.book.rows)
        XCTAssertThrowsError(try RecoveryKey().open(file))
        for index in [0, 8, 11, 16, 44, file.count - 1] {
            var damaged = file
            damaged[index] ^= 1
            XCTAssertThrowsError(try secret.open(damaged))
        }
        XCTAssertThrowsError(try secret.open(file.prefix(39)))
        #if os(macOS)
            if ProcessInfo.processInfo.environment["CUMULUS_INTEROP"] == "1" {
                let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                let child = Process()
                let input = Pipe()
                let output = Pipe()
                child.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                child.arguments = ["node", root.appendingPathComponent("tests/integration/rescue.mjs").path]
                child.environment = ["PATH": ProcessInfo.processInfo.environment["PATH"] ?? ""]
                child.standardInput = input
                child.standardOutput = output
                try child.run()
                try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(row))
                try input.fileHandleForWriting.close()
                let archive = output.fileHandleForReading.readDataToEndOfFile()
                child.waitUntilExit()
                XCTAssertEqual(child.terminationStatus, 0)
                XCTAssertEqual(file, archive)
                XCTAssertEqual(try secret.open(archive).notebook.goal, sample.notebook.goal)
            }
        #endif
    }
    func testEndpointDoesNotAcceptSecretsOrOriginConfusion() throws {
        let project = String(repeating: "b", count: 20)
        XCTAssertEqual(
            try SyncEndpoint(url: project, publishable: key).origin, "https://" + project + ".supabase.co")
        XCTAssertEqual(
            try SyncEndpoint(url: "https://cloud.example.org:8443/", publishable: key).origin,
            "https://cloud.example.org:8443")
        for u in [
            "http://cloud.example.org", "https://user@cloud.example.org", "https://cloud.example.org/a",
            "https://cloud.example.org?next=1", "https://cloud.example.org#frag", "https://one.test%2Ftwo.test",
            "https://bad.test\\@other.test", "file:///tmp/a", "https://one.test:70000", "https://.",
        ] {
            XCTAssertThrowsError(try SyncEndpoint(url: u, publishable: key))
        }
        for k in ["admin", "sb_secret_" + String(repeating: "b", count: 25), "", "broken.a.b"] {
            XCTAssertThrowsError(try SyncEndpoint(url: project, publishable: k))
        }
        let serialized = try JSONEncoder().encode([
            "origin": "https://unsafe.test/path", "publishable": key, "mode": "self_hosted",
        ])
        XCTAssertThrowsError(try JSONDecoder().decode(SyncEndpoint.self, from: serialized))
    }
    func testEnvelopeBindsOriginOwnerWorkspaceRevisionAndEdit() throws {
        let e = try SyncEndpoint(url: "https://one.example.com", publishable: key)
        let other = try SyncEndpoint(url: "https://two.example.com", publishable: key)
        let owner = UUID()
        let w = UUID()
        let key = RecoveryKey()
        let cur = SyncCursor(owner: owner, workspace: w, revision: 3, edit: UUID())
        let item = try SealedWorkspace.seal(example(), key: key, endpoint: e, cursor: cur)
        XCTAssertFalse(item.sealed.contains("Sample Income"))
        XCTAssertEqual(try item.open(key: key, endpoint: e, owner: owner, floor: cur).notebook.goal.target, 7600)
        XCTAssertThrowsError(try item.open(key: key, endpoint: other, owner: owner, floor: nil))
        XCTAssertThrowsError(try item.open(key: key, endpoint: e, owner: UUID(), floor: nil))
        XCTAssertThrowsError(
            try item.open(
                key: key, endpoint: e, owner: owner,
                floor: .init(owner: owner, workspace: w, revision: 4, edit: UUID())))
        XCTAssertThrowsError(
            try item.open(
                key: key, endpoint: e, owner: owner,
                floor: .init(owner: owner, workspace: w, revision: 3, edit: UUID())))
        for modified in [
            SealedWorkspace(owner_id: owner, workspace_id: w, revision: 4, edit_id: cur.edit, sealed: item.sealed),
            SealedWorkspace(
                owner_id: owner, workspace_id: UUID(), revision: 3, edit_id: cur.edit, sealed: item.sealed),
            SealedWorkspace(owner_id: owner, workspace_id: w, revision: 3, edit_id: UUID(), sealed: item.sealed),
        ] { XCTAssertThrowsError(try modified.open(key: key, endpoint: e, owner: owner, floor: nil)) }
    }

    #if DEBUG
        /// Only a disposable loopback stack is eligible for the mutating portion.
        func testTwoDeviceLoopback() async throws {
            let env = ProcessInfo.processInfo.environment
            guard let url = env["CUMULUS_LAB_ORIGIN"], ["http://127.0.0.1:55486", "http://127.0.0.1:56286"].contains(url),
                let publicKey = env["CUMULUS_LAB_PUBLIC"], let mail = env["CUMULUS_LAB_MAIL"]
            else {
                throw XCTSkip("Opt in with a local Supabase fixture")
            }
            let endpoint = try SyncEndpoint(url: url, publishable: publicKey)
            let api = CumulusAPI(endpoint)
            let address = "test-\(UUID().uuidString.lowercased())@example.com"
            func login() async throws -> SyncSession {
                try await api.requestCode(address)
                for _ in 0..<55 {
                    if let text = try? String(contentsOfFile: mail, encoding: .utf8),
                        text.lowercased().contains(address),
                        let range = text.range(of: #"Code [0-9]{6,10}"#, options: .regularExpression),
                        let session = try? await api.verify(address, code: String(text[range].dropFirst(5)))
                    {
                        return session
                    }
                    try await Task.sleep(for: .milliseconds(100))
                }
                throw CumulusIssue.code
            }
            let a = try await login()
            let k = RecoveryKey()
            let empty = try await api.read(a)
            XCTAssertNil(empty)
            let posted = try await api.write(example(), key: k, session: a, after: nil)
            try await Task.sleep(for: .milliseconds(1200))
            let b = try await login()
            XCTAssertEqual(a.owner, b.owner)
            let (rights, unchanged) = try await api.observe(a, after: posted.cursor)
            XCTAssertTrue(rights.registered)
            guard case .unchanged(let known) = unchanged else {
                return XCTFail("Unchanged sync fetched the full document")
            }
            XCTAssertEqual(known, posted.cursor)
            XCTAssertNil(unchanged.document)
            let fetched = try await api.read(b)
            let pull = try XCTUnwrap(fetched)
            var edited = try pull.open(
                key: RecoveryKey(code: k.code), endpoint: endpoint, owner: b.owner, floor: nil)
            XCTAssertEqual(edited.notebook.portfolio.count, 2)
            edited.note = "This local note is encrypted"
            let second = try await api.write(edited, key: k, session: b, after: pull.cursor)
            XCTAssertEqual(second.revision, 2)
            let (_, newer) = try await api.observe(a, after: posted.cursor)
            XCTAssertEqual(newer.cursor, second.cursor)
            XCTAssertEqual(newer.document?.sealed, second.sealed)
            do {
                _ = try await api.write(example(), key: k, session: a, after: posted.cursor)
                XCTFail("Stale revision accepted")
            } catch CumulusIssue.conflict {}
            let refreshed = try await api.renew(a, now: Date.distantFuture)
            let back = try await api.read(refreshed)
            XCTAssertEqual(
                try back?.open(key: k, endpoint: endpoint, owner: a.owner, floor: posted.cursor).note, edited.note)
            try await api.signOut(refreshed)
            do {
                _ = try await api.read(refreshed)
                XCTFail("Revoked session retained access")
            } catch CumulusIssue.expired {}
            try await api.erase(b, matching: second.cursor)
            let (_, missing) = try await api.observe(b, after: second.cursor)
            guard case .snapshot(nil) = missing else {
                return XCTFail("A deleted workspace appeared current")
            }
            let erased = try await api.read(b)
            XCTAssertNil(erased)
            try await api.close(b)
            do {
                _ = try await api.read(b)
                XCTFail("Deleted account retained access")
            } catch CumulusIssue.expired {}
        }
    #endif
}
