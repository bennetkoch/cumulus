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
            let fetched = try await api.read(b)
            let pull = try XCTUnwrap(fetched)
            var edited = try pull.open(
                key: RecoveryKey(code: k.code), endpoint: endpoint, owner: b.owner, floor: nil)
            XCTAssertEqual(edited.notebook.portfolio.count, 2)
            edited.note = "This local note is encrypted"
            let second = try await api.write(edited, key: k, session: b, after: pull.cursor)
            XCTAssertEqual(second.revision, 2)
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
