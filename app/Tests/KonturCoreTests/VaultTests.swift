import CryptoKit
import XCTest

@testable import KonturCore

final class VaultTests: XCTestCase, @unchecked Sendable {
    func testOlderAppsCannotSilentlyRemoveDashboards() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let key = SymmetricKey(size: .bits256)
        let vault = Vault(directory: path) { _ in key }
        let file = path.appendingPathComponent("workspace.kontur")
        let source = "id,date,amount,currency,merchant,category\nexample,2026-09-10,-9,EUR,fictional,coffee"
        var book = Notebook(try Importer.parse(Data(source.utf8)))
        let first = try await vault.save(book, replacing: nil)
        XCTAssertTrue(try Data(contentsOf: file).starts(with: "KONTUR01".utf8))
        let board = try book.publish(.init(.example(english: true, ending: "2026-11")))
        let second = try await vault.save(book, replacing: first)
        let encoded = try Data(contentsOf: file)
        XCTAssertTrue(encoded.starts(with: "KONTUR02".utf8))
        XCTAssertNil(encoded.range(of: Data(board.draft.title.utf8)))
        let loaded = try await vault.load()
        XCTAssertEqual(loaded.notebook.boards, [board])
        try book.removeBoard(board)
        _ = try await vault.save(book, replacing: second)
        XCTAssertTrue(try Data(contentsOf: file).starts(with: "KONTUR01".utf8))
    }

    func testOfflineStorageAndConcurrency() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let secret = SymmetricKey(size: .bits256)
        let a = Vault(directory: path) { _ in secret }
        let b = Vault(directory: path) { _ in secret }
        let rows = (1...6).map { "nonce-\($0),2025-0\($0)-05,-9\($0),EUR,veryprivate,coffee" }.joined(separator: "\n")
        var n = Notebook(try Importer.parse(Data(("id,date,amount,currency,merchant,category\n" + rows).utf8)))
        n.goal = Goal(target: 2050)
        try n.pin()
        do {
            try await a.save(Notebook(.demo()), replacing: nil)
            XCTFail()
        } catch VaultIssue.demo {}
        let first = try await a.save(n, replacing: nil)
        let loaded = try await b.load()
        XCTAssertEqual(loaded.notebook.goal, n.goal)
        XCTAssertEqual(loaded.notebook.matching[0].month, n.matching[0].month)
        XCTAssertEqual(loaded.notebook.portfolio.accounts[0].book.rows, n.portfolio.accounts[0].book.rows)
        let file = path.appendingPathComponent("workspace.kontur")
        let bytes = try Data(contentsOf: file)
        XCTAssertNil(bytes.range(of: Data("veryprivate".utf8)))
        let other = Vault(directory: path) { _ in SymmetricKey(size: .bits256) }
        do {
            _ = try await other.load()
            XCTFail()
        } catch VaultIssue.damaged {}
        let second = try await a.save(n, replacing: first)
        XCTAssertNotEqual(second, first)
        do {
            try await b.save(n, replacing: loaded.version)
            XCTFail()
        } catch VaultIssue.stale {}
        do {
            try await b.delete(expected: first)
            XCTFail()
        } catch VaultIssue.stale {}
        var bytes2 = try Data(contentsOf: file)
        XCTAssertNotEqual(bytes, bytes2)
        bytes2[35] ^= 1
        try bytes2.write(to: file, options: .atomic)
        do {
            _ = try await a.load()
            XCTFail()
        } catch VaultIssue.damaged {}
        do {
            try await a.save(n, replacing: second)
            XCTFail()
        } catch VaultIssue.damaged {}
        try bytes.write(to: file, options: .atomic)
        try await b.delete(expected: first)
        do {
            _ = try await a.load()
            XCTFail()
        } catch VaultIssue.empty {}
    }
}
