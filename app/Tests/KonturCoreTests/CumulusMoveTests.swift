#if DEBUG && os(macOS)
import CryptoKit
import Foundation
@testable import KonturCore
import XCTest

/// Exercises the shipping controller against three freshly provisioned lab
/// backends. The harness supplies only a disposable public key and a mail sink.
@MainActor final class CumulusMoveTests: XCTestCase {
    private func client(_ folder: URL) -> CumulusController {
        let key = SymmetricKey(size: .bits256)
        let store = CumulusDevice(
            directory: folder.appendingPathComponent(UUID().uuidString),
            key: { _ in key }, eraseKey: {})
        return CumulusController(disk: store, authorize: {})
    }

    private func signIn(
        _ device: CumulusController, _ endpoint: SyncEndpoint, _ address: String, _ mail: URL
    ) async throws {
        await device.prepare()
        // Several devices sign in to the same synthetic account in one run.
        try await Task.sleep(for: .milliseconds(1250))
        let previous = try? Data(contentsOf: mail)
        try await CumulusAPI(endpoint).requestCode(address)
        for _ in 0..<80 {
            if let data = try? Data(contentsOf: mail), data != previous,
                let text = String(data: data, encoding: .utf8), text.lowercased().contains(address),
                let match = text.range(of: #"Code [0-9]{6,10}"#, options: .regularExpression)
            {
                guard await device.connect(to: endpoint, address: address, code: String(text[match].dropFirst(5))) else {
                    throw device.issue ?? CumulusIssue.code
                }
                if let issue = device.issue { throw issue }
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw CumulusIssue.code
    }

    private func moveIn(_ folder: URL) throws -> CumulusDocument {
        let input = try Data(contentsOf: folder.appendingPathComponent("input.cmbackup"))
        let code = try String(contentsOf: folder.appendingPathComponent("input.key"), encoding: .utf8)
        let doc = try RecoveryKey(code: code).open(input)
        XCTAssertThrowsError(try RecoveryKey().open(input))
        XCTAssertNil(input.range(of: Data("Fictional shop".utf8)))
        return doc
    }

    // Goal.protect is a Set. JSON object keys are sorted on export, but
    // Set elements can be serialized in any order after a decode.
    private func assertSame(_ actual: CumulusDocument?, _ expected: CumulusDocument) throws {
        var copy = try XCTUnwrap(actual)
        var reference = expected
        XCTAssertEqual(copy.notebook.goal, reference.notebook.goal)
        copy.notebook.goal.protect = []
        reference.notebook.goal.protect = []
        XCTAssertEqual(try copy.exportJSON(), try reference.exportJSON())
    }

    private func moveOut(_ document: CumulusDocument, _ folder: URL) throws {
        let key = RecoveryKey()
        let envelope = try key.archive(document)
        try assertSame(key.open(envelope), document)
        try envelope.write(to: folder.appendingPathComponent("output.cmbackup"), options: .withoutOverwriting)
        try Data(key.code.utf8).write(to: folder.appendingPathComponent("output.key"), options: .withoutOverwriting)
    }

    func testPortableWorkspace() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let phase = env["CUMULUS_MOVE_PHASE"], ["origin", "free", "active", "revoked", "return"].contains(phase),
            let mailPath = env["CUMULUS_LAB_MAIL"], let address = env["CUMULUS_MOVE_ADDRESS"],
            address.range(of: #"^test-[0-9a-f-]{36}@example\.com\z"#, options: .regularExpression) != nil,
            let publishable = env["CUMULUS_LAB_PUBLIC"],
            env["CUMULUS_LAB_ORIGIN"] == "http://127.0.0.1:56286"
        else { throw XCTSkip("Use npm run test:move with the isolated local lab") }
        let mail = URL(fileURLWithPath: mailPath)
        let folder = mail.deletingLastPathComponent()
        guard mail.lastPathComponent == "testmail.txt", folder.lastPathComponent == "private",
            folder.deletingLastPathComponent().lastPathComponent.hasPrefix("cumulus-lab-") else {
            throw CumulusIssue.invalid
        }
        let managed = phase != "origin" && phase != "return"
        let endpoint = try SyncEndpoint(
            url: "http://127.0.0.1:56286", publishable: publishable, mode: managed ? .managed : .selfHosted)
        let first = client(folder)
        await first.prepare()
        if phase == "revoked" {
            try await signIn(first, endpoint, address, mail)
            XCTAssertEqual(first.access?.write, false)
            XCTAssertEqual(first.step, .unlockCopy)
            let code = try String(contentsOf: folder.appendingPathComponent("reopen.key"), encoding: .utf8)
            await first.openRemote(code: code)
            XCTAssertEqual(first.revision, 1)
            await first.setAutomatic(false)
            var doc = try XCTUnwrap(first.document)
            XCTAssertEqual(doc.note, "Edited in managed sync")
            doc.note = "Offline after cancellation"
            guard await first.replace(with: doc) else { throw first.issue ?? CumulusIssue.invalid }
            await first.sync()
            XCTAssertTrue(first.dirty)
            XCTAssertEqual(first.step, .purchase)
            XCTAssertEqual(first.revision, 1)
            try moveOut(try XCTUnwrap(first.document), folder)
            await first.closeAccount()
            XCTAssertNil(first.document)
            XCTAssertFalse(first.connected)
            return
        }

        var doc: CumulusDocument
        if phase == "origin" {
            doc = try CumulusDocument.empty(name: "Fictional household")
            let account = try XCTUnwrap(doc.notebook.portfolio.accounts.first?.id)
            try doc.addEntry(
                account: account, day: "2026-02-02", name: "Fictional shop",
                amount: -1275, kind: .purchase, category: .coffee)
            doc.note = "Created on my server"
            doc.notebook.goal = Goal(target: 8000)
        } else {
            doc = try moveIn(folder)
            XCTAssertEqual(doc.note, phase == "return" ? "Offline after cancellation" : "Created on my server")
            if phase == "active" { doc.note = "Edited in managed sync" }
        }
        XCTAssertEqual(doc.notebook.portfolio.count, 1)
        XCTAssertEqual(doc.notebook.goal.target, 8000)
        XCTAssertEqual(try doc.notebook.book.rows.first?.amount, -1275)
        guard await first.replace(with: doc) else { throw first.issue ?? CumulusIssue.invalid }
        try await signIn(first, endpoint, address, mail)
        if phase == "free" {
            XCTAssertEqual(first.access?.write, false)
            XCTAssertEqual(first.step, .purchase)
            await first.beginUpload()
            XCTAssertNil(first.revision)
            XCTAssertNil(first.keyToSave)
            try assertSame(first.document, doc)
            await first.disconnect()
            XCTAssertFalse(first.connected)
            XCTAssertNotNil(first.document)
            return
        }
        XCTAssertEqual(first.access?.write, true)
        XCTAssertEqual(first.step, .connected)
        await first.beginUpload()
        let recovery = try XCTUnwrap(first.keyToSave)
        await first.keyConfirmed(String(recovery.suffix(6)))
        XCTAssertEqual(first.revision, 1)
        await first.setAutomatic(false)

        let second = client(folder)
        try await signIn(second, endpoint, address, mail)
        XCTAssertEqual(second.step, .unlockCopy)
        await second.openRemote(code: recovery)
        XCTAssertEqual(second.revision, 1)
        let pulled = try XCTUnwrap(second.document)
        try assertSame(pulled, doc)
        if phase == "active" {
            try Data(recovery.utf8).write(to: folder.appendingPathComponent("reopen.key"), options: .withoutOverwriting)
            await second.disconnect()
            await first.disconnect()
            XCTAssertFalse(second.connected)
            XCTAssertFalse(first.connected)
        } else {
            if phase == "origin" { try moveOut(pulled, folder) }
            await second.closeAccount()
            XCTAssertFalse(second.connected)
            await first.sync()
            XCTAssertEqual(first.issue, .expired)
            try assertSame(first.document, doc)
            await first.forgetDevice()
            XCTAssertNil(first.document)
        }
    }
}
#endif
