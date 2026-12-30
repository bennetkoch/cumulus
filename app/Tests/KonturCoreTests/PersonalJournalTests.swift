import Foundation
import XCTest

@testable import KonturCore

final class PersonalJournalTests: XCTestCase {
    let day = "2026-12-01"

    func testOneAccountAndNoIdentifyingFields() throws {
        var document = try CumulusDocument.empty(name: "Private label")
        let first = try XCTUnwrap(document.notebook.portfolio.accounts.first?.id)
        XCTAssertThrowsError(try Journal.personal(document, account: first, asOf: day))
        try document.addEntry(
            account: first, day: "2026-11-30", name: "Fictional north", amount: -1563,
            kind: .purchase, category: .groceries)
        try document.addEntry(
            account: first, day: "2026-11-30", name: "Fictional south", amount: 108,
            kind: .refund, category: .groceries)
        document.note = "Sample note"
        try document.addAccount(name: "Second account", currency: "GBP")
        let second = try XCTUnwrap(document.notebook.portfolio.accounts.last?.id)
        try document.addEntry(
            account: second, day: "2026-11-30", name: "Fictional third", amount: 9825,
            kind: .income, category: .other)

        let data = try Journal.personal(document, account: first, asOf: day)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? Payload)
        XCTAssertEqual(Set(object.keys), ["schema", "as_of", "rows"])
        XCTAssertEqual(object["schema"] as? String, "kontur.journal.v1")
        XCTAssertEqual(object["as_of"] as? String, day)
        let rows = try XCTUnwrap(object["rows"] as? [Payload])
        XCTAssertEqual(rows.count, 2)
        for row in rows {
            XCTAssertEqual(Set(row.keys), ["account", "currency", "date", "amount_minor", "category", "status", "kind"])
            XCTAssertEqual(row["account"] as? String, "account_1")
            XCTAssertEqual(row["currency"] as? String, "EUR")
            XCTAssertEqual(row["category"] as? String, "groceries")
            XCTAssertEqual(row["status"] as? String, "booked")
        }
        XCTAssertEqual(rows.compactMap { $0["amount_minor"] as? Int }.sorted(), [-1563, 108])
        for secret in [first.uuidString, second.uuidString, "Private label", "Sample note", "Fictional", "GBP"] {
            XCTAssertNil(data.range(of: Data(secret.utf8)))
        }
        XCTAssertThrowsError(try Journal.personal(document, account: UUID(), asOf: day))
        XCTAssertThrowsError(try Journal.personal(document, account: first, asOf: "2026-02-31"))
        let sample = CumulusDocument(Notebook(.demo()))
        let sampleID = try XCTUnwrap(sample.notebook.portfolio.accounts.first?.id)
        XCTAssertThrowsError(try Journal.personal(sample, account: sampleID, asOf: day))
        // The separate, unscoped notebook path must still reject owner workspaces.
        XCTAssertThrowsError(try Journal.encodeLocal(document.notebook, asOf: day))
    }

    func testSheetQuotesFormulaPrefixes() throws {
        var document = try CumulusDocument.empty(name: "Demo")
        let id = try XCTUnwrap(document.notebook.portfolio.accounts.first?.id)
        for value in ["=1+1", "＝1+1", "＠name", "+2", "－8"] {
            try document.addEntry(
                account: id, day: day, name: value, amount: -100, kind: .purchase, category: .other)
        }
        let text = String(decoding: try document.sheetCSV(), as: UTF8.self)
        for name in ["=1+1", "＝1+1", "＠name", "+2", "－8"] {
            XCTAssertTrue(text.contains("\"'" + name + "\""))
        }
        XCTAssertTrue(text.contains(",-100,"))
    }

    #if os(macOS)
        func testReviewedProviderFilesThroughSwiftAndOfflineReader() throws {
            guard ProcessInfo.processInfo.environment["CUMULUS_INTEROP"] == "1" else {
                throw XCTSkip("Set CUMULUS_INTEROP=1 for the Node and Swift round trip.")
            }
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let script = root.appendingPathComponent("tests/integration/portable.mjs")
            func bridge(_ fixture: String, data: Data? = nil) throws -> Data {
                let child = Process()
                let input = Pipe()
                let output = Pipe()
                child.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                child.arguments = ["node", script.path, data == nil ? "export" : "read", fixture]
                child.environment = ["PATH": ProcessInfo.processInfo.environment["PATH"] ?? ""]
                child.standardInput = input
                child.standardOutput = output
                try child.run()
                if let data { try input.fileHandleForWriting.write(contentsOf: data) }
                try input.fileHandleForWriting.close()
                let bytes = try output.fileHandleForReading.readToEnd() ?? Data()
                child.waitUntilExit()
                XCTAssertEqual(child.terminationStatus, 0)
                return bytes
            }

            for fixture in ["finanze", "rails"] {
                let csv = try bridge(fixture)
                let book = try Importer.parse(csv, through: "2026-11")
                let document = CumulusDocument(Notebook(book))
                let id = try XCTUnwrap(document.notebook.portfolio.accounts.first?.id)
                let bytes = try Journal.personal(document, account: id, asOf: day)
                XCTAssertEqual(try bridge(fixture, data: bytes), Data("OK".utf8))
            }
        }
    #endif
}
