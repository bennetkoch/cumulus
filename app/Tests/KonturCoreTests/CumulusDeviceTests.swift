import CryptoKit
import Foundation
import XCTest

@testable import KonturCore

final class CumulusDeviceTests: XCTestCase, @unchecked Sendable {
    func testFileIsSealedExclusiveAndRestartable() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let key = SymmetricKey(size: .bits256)
        let store = CumulusDevice(directory: url, key: { _ in key }, eraseKey: {})
        var state = DeviceWorkspace()
        var doc = try CumulusDocument.empty()
        doc.note = "sample text should not appear on disk"
        try state.change(doc)
        let revision = try await store.save(state, expected: nil)
        let file = url.appendingPathComponent("personal.cmdevice")
        let bytes = try Data(contentsOf: file)
        XCTAssertNil(bytes.range(of: Data(doc.note.utf8)))
        let loaded = try await store.load()
        XCTAssertEqual(loaded?.data.document?.note, doc.note)
        let wrong = CumulusDevice(directory: url, key: { _ in SymmetricKey(size: .bits256) }, eraseKey: {})
        do {
            _ = try await wrong.load()
            XCTFail()
        } catch CumulusIssue.invalid {}
        let newer = try await store.save(state, expected: revision)
        do {
            _ = try await store.save(state, expected: revision)
            XCTFail()
        } catch CumulusIssue.stale {}
        do {
            try await store.remove(expected: revision)
            XCTFail()
        } catch CumulusIssue.stale {}
        try await store.remove(expected: newer)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
    func testOfflineManualAndImportGuards() throws {
        var d = try CumulusDocument.empty(name: "Travel")
        let a = try XCTUnwrap(d.notebook.portfolio.accounts.first?.id)
        for value in [Int.min, Int.max, 0, 200] {
            XCTAssertThrowsError(
                try d.addEntry(
                    account: a, day: "2026-07-04", name: "Test", amount: value, kind: .purchase, category: .travel))
        }
        try d.addEntry(
            account: a, day: "2026-07-04", name: "Train", amount: -1599, kind: .purchase, category: .travel)
        try d.addAccount(name: "Home", currency: "USD")
        XCTAssertEqual(d.notebook.portfolio.accounts.count, 2)
        XCTAssertEqual(try d.notebook.book.rows.count, 0)
        try d.notebook.select("EUR")
        XCTAssertEqual(try d.notebook.book.rows.first?.amount, -1599)
        _ = try CumulusDocument.restoreJSON(d.exportJSON())
    }
    #if DEBUG
        @MainActor func testEndToEndTwoClientsAndDivergence() async throws {
            let env = ProcessInfo.processInfo.environment
            guard let url = env["CUMULUS_LAB_ORIGIN"], ["http://127.0.0.1:55486", "http://127.0.0.1:56286"].contains(url),
                let publishable = env["CUMULUS_LAB_PUBLIC"], let mail = env["CUMULUS_LAB_MAIL"]
            else {
                throw XCTSkip("Use disposable loopback stack")
            }
            let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: path) }
            func make(_ tag: String) -> CumulusController {
                let key = SymmetricKey(size: .bits256)
                return CumulusController(
                    disk: CumulusDevice(
                        directory: path.appendingPathComponent(tag), key: { _ in key }, eraseKey: {}), authorize: {}
                )
            }
            let a = make("mac")
            let b = make("phone")
            let ep = try SyncEndpoint(url: url, publishable: publishable)
            let address = "test-" + UUID().uuidString.lowercased() + "@example.com"
            func login(_ model: CumulusController) async throws {
                await model.prepare()
                try await CumulusAPI(ep).requestCode(address)
                for _ in 0..<45 {
                    if let text = try? String(contentsOfFile: mail, encoding: .utf8),
                        let place = text.range(of: #"Code [0-9]{6,10}"#, options: .regularExpression),
                        text.lowercased().contains(address),
                        await model.connect(to: ep, address: address, code: String(text[place].dropFirst(5)))
                    {
                        return
                    }
                    try await Task.sleep(for: .milliseconds(100))
                }
                throw model.issue ?? CumulusIssue.code
            }
            await a.prepare()
            let local = try CumulusDocument.empty(name: "Fictional")
            let saved = await a.replace(with: local)
            XCTAssertTrue(saved)
            try await login(a)
            XCTAssertEqual(a.step, .connected)
            await a.beginUpload()
            let recovery = try XCTUnwrap(a.keyToSave)
            await a.keyConfirmed("x")
            XCTAssertEqual(a.issue, .wrongKey)
            XCTAssertNil(a.revision)
            await a.keyConfirmed(String(recovery.suffix(6)))
            XCTAssertEqual(a.revision, 1)
            await a.setAutomatic(false)
            try await Task.sleep(for: .milliseconds(1200))
            try await login(b)
            XCTAssertEqual(b.step, .unlockCopy)
            await b.openRemote(code: RecoveryKey().code)
            XCTAssertEqual(b.issue, .wrongKey)
            XCTAssertNil(b.document)
            await b.openRemote(code: recovery)
            XCTAssertEqual(b.revision, 1)
            await b.setAutomatic(false)
            var first = try XCTUnwrap(a.document)
            var second = try XCTUnwrap(b.document)
            first.note = "saved on the Mac"
            second.note = "unsent phone edits"
            _ = await a.replace(with: first)
            _ = await b.replace(with: second)
            await a.sync()
            await b.sync()
            XCTAssertEqual(b.step, .conflict)
            XCTAssertEqual(b.document?.note, second.note)
            await b.resolve(useServer: false)
            XCTAssertEqual(b.revision, 3)
            await a.sync()
            XCTAssertEqual(a.document?.note, second.note)
            b.lock()
            XCTAssertTrue(b.locked)
            XCTAssertNil(b.document)
            XCTAssertNil(b.endpoint)
            await b.unlock()
            XCTAssertEqual(b.document?.note, second.note)
            await b.removeServerCopy()
            await a.sync()
            XCTAssertEqual(a.step, .removed)
            XCTAssertNotNil(a.document)
            await b.closeAccount()
            XCTAssertFalse(b.connected)
            XCTAssertNil(b.document)
            await a.sync()
            XCTAssertEqual(a.issue, .expired)
            await a.forgetDevice()
            XCTAssertNil(a.document)
        }
    #endif
}
