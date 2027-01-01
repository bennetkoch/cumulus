#if DEBUG && os(macOS)
import CryptoKit
import Foundation
@testable import KonturCore
import XCTest

/// Exercises the shipping controller against three freshly provisioned lab
/// backends. The harness supplies only a disposable public key and a mail sink.
@MainActor final class CumulusMoveTests: XCTestCase {
    private func testDisk(_ folder: URL) -> CumulusDevice {
        let key = SymmetricKey(size: .bits256)
        return CumulusDevice(
            directory: folder.appendingPathComponent(UUID().uuidString),
            key: { _ in key }, eraseKey: {})
    }

    private func client(_ folder: URL) -> CumulusController {
        CumulusController(disk: testDisk(folder), authorize: {})
    }

    private func plan(_ limit: Int) -> BoardDraft {
        BoardDraft(id: "monthly-check", title: "Keep one limit in sight", currency: "EUR", blocks: [
            .init(.note, text: "Recheck the total after each new purchase."),
            .init(.budget, amount: limit, start: Book.previousMonth),
            .init(.trend, measure: .spending)
        ])
    }

    // Exercise the Mac tool and its encrypted write path before any network
    // activity. The Linux runner has no native Mac authorization UI.
    private func addPlan(_ document: CumulusDocument, to model: CumulusController,
                         on disk: CumulusDevice) async throws -> CumulusDocument {
        guard await model.replace(with: document) else { throw model.issue ?? CumulusIssue.invalid }
        #if os(macOS)
            let share = AgentShare()
            let preview = try await disk.projection()
            try preview.allow(share, tools: [BoardTools.progress, BoardTools.publish], minutes: 5)
            defer { share.revoke() }
            let pipe = Transport(share, dashboards: true)
            let handshake = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#
            _ = pipe.respond(Data(handshake.utf8))
            func publish(_ draft: BoardDraft, prior: String? = nil) throws -> String {
                let arguments = try XCTUnwrap(
                    JSONSerialization.jsonObject(with: BoardRequest(draft, expected: prior ?? "new").encoded()) as? Payload)
                let call: Payload = [
                    "jsonrpc": "2.0", "id": prior == nil ? 2 : 3, "method": "tools/call",
                    "params": ["name": BoardTools.publish, "arguments": arguments] as Payload
                ]
                let request = try JSONSerialization.data(withJSONObject: call)
                let bytes = try XCTUnwrap(pipe.respond(request))
                let response = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? Payload)
                let result = try XCTUnwrap(response["result"] as? Payload)
                let saved = try XCTUnwrap(result["structuredContent"] as? Payload)
                XCTAssertEqual(saved["status"] as? String, "saved_on_mac")
                return try XCTUnwrap(saved["revision"] as? String)
            }
            let revision = try publish(plan(6000))
            let current = try publish(plan(5000), prior: revision)
            await model.refreshAgentBoards()
            XCTAssertEqual(model.document?.notebook.boards.first?.revision, current)
        #else
            var local = document
            let previous = try local.notebook.publish(BoardRequest(plan(6000)))
            _ = try local.notebook.publish(BoardRequest(plan(5000), expected: previous.revision))
            guard await model.replace(with: local) else { throw model.issue ?? CumulusIssue.invalid }
        #endif
        let saved = try XCTUnwrap(model.document)
        try checkPlan(saved, spent: 1275)
        return saved
    }

    private func checkPlan(_ document: CumulusDocument, spent: Int) throws {
        let board = try XCTUnwrap(document.notebook.boards.first)
        XCTAssertEqual(board.draft, plan(5000))
        XCTAssertEqual(board.previous?.draft, plan(6000))
        let facts = BoardFacts(try document.notebook.book)
        let latest = try XCTUnwrap(facts.evaluate(board.draft.blocks[1]).last)
        XCTAssertEqual(latest.actual, spent)
        XCTAssertEqual(latest.status, .pending)
        XCTAssertNil(latest.difference)
    }

    func testAgentRevisionSurvivesTransferAndRecalculatesAfterLocalEntry() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let disk = testDisk(folder)
        let model = CumulusController(disk: disk, authorize: {})
        await model.prepare()
        var doc = try CumulusDocument.empty()
        let id = try XCTUnwrap(doc.notebook.portfolio.accounts.first?.id)
        let day = Book.shift(Book.previousMonth, 1) + "-01"
        try doc.addEntry(account: id, day: day, name: "Fictional shop", amount: -1275, kind: .purchase, category: .coffee)
        let saved = try await addPlan(doc, to: model, on: disk)
        let key = RecoveryKey()
        var copy = try key.open(key.archive(saved))
        try copy.addEntry(account: id, day: day, name: "Paper Store", amount: -4300, kind: .purchase, category: .other)
        try checkPlan(copy, spent: 5575)
        XCTAssertEqual(saved.notebook.boards.first?.revision, copy.notebook.boards.first?.revision)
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

    // The sample report is checked into this repository. Use its own
    // timestamp, so a test never needs a live owner service or a consent.
    private func localReport() throws -> CumulusDocument {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("examples/workspace.json")
        let bytes = try Data(contentsOf: path)
        let raw = try XCTUnwrap(JSONDecoder().decode(SharedAPI.Response.self, from: bytes).report)
        let report = try SharedReport(raw, now: XCTUnwrap(SharedReport.timestamp(raw.generated)))
        let copy = try CumulusDocument.importing(report)
        let owner = String(repeating: "a", count: 64)
        let other = String(repeating: "b", count: 64)
        let scoped = try CumulusDocument.importing(report, profile: owner)
        XCTAssertThrowsError(try CumulusDocument.importing(report, profile: "invalid"))
        XCTAssertThrowsError(try copy.updating(from: report, profile: owner))
        XCTAssertThrowsError(try scoped.updating(from: report, profile: other))
        let retry = try scoped.updating(from: report, profile: owner)
        XCTAssertTrue(retry.changes.isEmpty)
        XCTAssertEqual(try retry.document.exportJSON(), try scoped.exportJSON())
        XCTAssertFalse(String(decoding: try scoped.exportJSON(), as: UTF8.self).contains(owner))
        let accounts = copy.notebook.portfolio.accounts
        XCTAssertEqual(accounts.count, report.body.accounts.count)
        XCTAssertEqual(copy.notebook.portfolio.count, report.body.entries.count)
        XCTAssertGreaterThan(accounts.count, 1)
        XCTAssertGreaterThan(report.body.entries.count, 0)
        for (original, imported) in zip(report.body.accounts, accounts) {
            let entries = report.body.entries.filter { $0.account == original.id }
            XCTAssertEqual(imported.book.currency, original.currency)
            XCTAssertEqual(imported.book.rows.map(\.amount).sorted(), entries.map(\.amount).sorted())
            XCTAssertEqual(imported.book.rows.map(\.date).sorted(), entries.map(\.date).sorted())
            XCTAssertTrue(Set(imported.book.rows.map(\.id)).isDisjoint(with: entries.map(\.id)))
        }
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: copy.exportJSON()) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["format", "notebook", "note", "updated"])
        XCTAssertEqual(try Data(contentsOf: path), bytes)
        return copy
    }

    func testOwnerCopyIsLocalAndRejectsAnOutdatedConfirmation() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let device = client(folder)
        await device.prepare()
        let proposed = try localReport()
        var existing = try CumulusDocument.empty()
        existing.note = "Saved while reviewing a transfer"
        guard await device.replace(with: existing) else { throw device.issue ?? CumulusIssue.invalid }
        let rejected = await device.acceptLocalCopy(proposed, expected: nil)
        XCTAssertFalse(rejected)
        XCTAssertEqual(device.issue, .stale)
        try assertSame(device.document, existing)
        let version = try XCTUnwrap(device.version)
        guard await device.acceptLocalCopy(proposed, expected: version) else {
            throw device.issue ?? CumulusIssue.invalid
        }
        XCTAssertFalse(device.connected)
        XCTAssertFalse(device.automatic)
        XCTAssertNil(device.revision)
        XCTAssertNil(device.endpoint)
        try assertSame(device.document, proposed)
    }

    // Exercise the Mac transfer action while a real lab session is active.
    // The previously synced document must be unchanged on the second client
    // until the user separately requests an upload.
    private func checkLocalTransfer(
        _ first: CumulusController, _ second: CumulusController, original: CumulusDocument
    ) async throws -> CumulusDocument {
        let copy = try localReport()
        await first.setAutomatic(true)
        XCTAssertTrue(first.automatic)
        let version = try XCTUnwrap(first.version)
        guard await first.acceptLocalCopy(copy, expected: version) else {
            throw first.issue ?? CumulusIssue.invalid
        }
        XCTAssertFalse(first.automatic)
        XCTAssertTrue(first.dirty)
        try assertSame(first.document, copy)
        await first.foreground()
        // Allow the ordinary two-second debounce window to pass.
        try await Task.sleep(for: .milliseconds(2300))
        await second.sync()
        XCTAssertNil(second.issue)
        XCTAssertEqual(first.revision, 1)
        XCTAssertEqual(second.revision, 1)
        try assertSame(second.document, original)
        await first.sync()
        XCTAssertNil(first.issue)
        XCTAssertEqual(first.revision, 2)
        XCTAssertFalse(first.dirty)
        await second.sync()
        XCTAssertNil(second.issue)
        XCTAssertEqual(second.revision, 2)
        try assertSame(second.document, copy)
        return copy
    }

    func testPortableWorkspace() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let phase = env["CUMULUS_MOVE_PHASE"],
            ["origin", "free", "active", "revoked", "return", "desktop", "receive"].contains(phase),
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
        let managed = ["free", "active", "revoked"].contains(phase)
        let endpoint = try SyncEndpoint(
            url: "http://127.0.0.1:56286", publishable: publishable, mode: managed ? .managed : .selfHosted)
        let initialDisk = testDisk(folder)
        let first = CumulusController(disk: initialDisk, authorize: {})
        await first.prepare()
        if phase == "receive" {
            try await signIn(first, endpoint, address, mail)
            XCTAssertEqual(first.step, .unlockCopy)
            let code = try String(contentsOf: folder.appendingPathComponent("reopen.key"), encoding: .utf8)
            await first.openRemote(code: code)
            let restored = try XCTUnwrap(first.document)
            XCTAssertEqual(first.revision, 2)
            XCTAssertEqual(restored.note, "Created on my server")
            XCTAssertEqual(restored.notebook.goal.target, 8000)
            let entries = try restored.notebook.book.rows
            XCTAssertEqual(entries.count, 2)
            try checkPlan(restored, spent: 5575)
            XCTAssertTrue(entries.contains { $0.merchant == "Fictional shop" && $0.amount == -1275 })
            XCTAssertTrue(entries.contains { $0.merchant == "Paper Store" && $0.amount == -4300 })
            await first.closeAccount()
            XCTAssertFalse(first.connected)
            XCTAssertNil(first.document)
            return
        }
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
            try checkPlan(doc, spent: 1275)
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
        if phase == "origin" || phase == "desktop" {
            doc = try CumulusDocument.empty(name: "Fictional household")
            let account = try XCTUnwrap(doc.notebook.portfolio.accounts.first?.id)
            try doc.addEntry(
                account: account, day: Book.shift(Book.previousMonth, 1) + "-01", name: "Fictional shop",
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
        if phase == "origin" || phase == "desktop" {
            doc = try await addPlan(doc, to: first, on: initialDisk)
        } else {
            try checkPlan(doc, spent: 1275)
            guard await first.replace(with: doc) else { throw first.issue ?? CumulusIssue.invalid }
        }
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

        if phase == "desktop" {
            try Data(recovery.utf8).write(to: folder.appendingPathComponent("reopen.key"), options: .withoutOverwriting)
            await first.disconnect()
            XCTAssertFalse(first.connected)
            return
        }

        let second = client(folder)
        try await signIn(second, endpoint, address, mail)
        XCTAssertEqual(second.step, .unlockCopy)
        await second.openRemote(code: recovery)
        XCTAssertEqual(second.revision, 1)
        let pulled = try XCTUnwrap(second.document)
        try assertSame(pulled, doc)
        try checkPlan(pulled, spent: 1275)
        if phase == "active" {
            try Data(recovery.utf8).write(to: folder.appendingPathComponent("reopen.key"), options: .withoutOverwriting)
            await second.disconnect()
            await first.disconnect()
            XCTAssertFalse(second.connected)
            XCTAssertFalse(first.connected)
        } else {
            if phase == "origin" {
                try moveOut(pulled, folder)
                doc = try await checkLocalTransfer(first, second, original: pulled)
            }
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
