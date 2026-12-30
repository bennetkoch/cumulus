// Standalone Swift interoperability test. Creates both kinds of archive
// from invented data. Accepts no input paths, credentials or URLs.
import Foundation
@testable import KonturCore

@main enum BackupProbe {
    enum Check: Error { case setup, export, roundTrip }

    static func main() throws {
        guard CommandLine.arguments.count == 1 else { throw Check.setup }
        var document = try CumulusDocument.empty(name: "Fictional account")
        guard let id = document.notebook.portfolio.accounts.first?.id else { throw Check.setup }
        try document.addEntry(
            account: id, day: "2026-10-12", name: "Fictional café",
            amount: -425, kind: .purchase, category: .coffee
        )
        try document.addEntry(
            account: id, day: "2026-10-13", name: "Fictional income",
            amount: 108750, kind: .income, category: .other
        )
        document.note = "Synthetic / Rücklage"
        let key = RecoveryKey()
        let backup = try key.archive(document)
        let expected = try document.exportJSON()
        let sync = RecoveryKey()
        let endpoint = try SyncEndpoint(
            url: "https://sync.example.invalid",
            publishable: "sb_publishable_" + String(repeating: "a", count: 21))
        let cursor = SyncCursor(owner: UUID(), workspace: UUID(), revision: 17, edit: UUID())
        let row = try SealedWorkspace.seal(document, key: sync, endpoint: endpoint, cursor: cursor)
        // The same operator code as a real recovery. Only a synthetic row
        // enters this child, never either of the owner's keys or a real DB.
        let rescue = try child("rescue.mjs", packet: JSONEncoder().encode(row))
        guard rescue.starts(with: Data("CMRESC01".utf8)),
            try sync.open(rescue).exportJSON() == expected
        else { throw Check.roundTrip }
        for (secret, file) in [(key, backup), (sync, rescue)] {
            let actual = try child(
                "backup.mjs", packet: Data(secret.code.utf8) + file,
                flags: ["--synthetic-interoperability"])
            let restored = try CumulusDocument.restoreJSON(actual)
            guard actual == expected, restored.note == document.note,
                restored.notebook.portfolio.count == 2,
                restored.notebook.portfolio.accounts.first?.id == id
            else { throw Check.roundTrip }
        }
        try journal()
        print("PASS Swift → Web Crypto → CumulusDocument, exact JSON and two synthetic entries")
        print("PASS Swift → host snapshot → one encrypted rescue file → native and Web Crypto imports")
    }

    private static func journal() throws {
        let day = "2026-12-01"
        var rows = [Entry]()
        func append(_ name: String, _ amount: Int, _ kind: Movement, _ resolvable: Bool = true) {
            rows.append(Entry(
                id: "r-\(rows.count)", date: "2026-11-26", amount: amount,
                merchant: name, category: .other, kind: kind, resolvable: resolvable))
        }
        append("Fictional Café", -404, .review)
        append("Fictional Cafe", -333, .review)
        append("Fictional Café", -291, .review)
        append("Fictional Cafe", 511, .review)
        append("Fictional Cafe", -289, .review, false)
        append("Fictional Cafe", -987, .pending, false)
        append("A fictional transfer", -166, .transfer)
        append("Fictional Café", 94, .refund)
        // Exercise every character in the browser's limited folding set.
        let scalars = Array(32...126) + Array(192...214) + Array(216...246) + Array(248...255) + [7838]
        for offset in stride(from: 0, to: scalars.count, by: 11) {
            let codepoints = scalars.dropFirst(offset).prefix(11).compactMap { UnicodeScalar($0) }
            let name = codepoints.map { String($0) }.joined(separator: "x")
            append("Fictional \(offset) y" + name + "z", -100 - offset, .purchase)
        }
        let ledger = Book(origin: .csv, currency: "EUR", rows: rows, duplicates: 0, lastMonth: "2026-11")
        var data = CumulusDocument(Notebook(ledger), note: "Synthetic only")
        guard let id = data.notebook.portfolio.accounts.first?.id else { throw Check.setup }
        try data.notebook.portfolio.resolve(
            id.uuidString + ":r-0", as: .purchase, category: .dining, remember: true)
        try data.notebook.portfolio.resolve(
            id.uuidString + ":r-2", as: .transfer, category: .other)
        for row in rows where row.kind == .purchase || row.kind == .refund {
            data.notebook.portfolio.assign(row.normalized, to: .coffee, currency: "EUR")
        }
        try data.addAccount(name: "Fictional second account", currency: "GBP")
        guard let second = data.notebook.portfolio.accounts.last?.id else { throw Check.setup }
        try data.addEntry(account: second, day: day, name: "Excluded", amount: 25, kind: .income, category: .other)
        let expected = try Journal.personal(data, account: id, asOf: day)
        let key = RecoveryKey()
        let input = try Data(key.code.utf8) + key.archive(data)
        let actual = try child("backup.mjs", packet: input, flags: ["--synthetic-journal"])
        guard let native = try JSONSerialization.jsonObject(with: expected) as? NSDictionary,
            let web = try JSONSerialization.jsonObject(with: actual) as? NSDictionary,
            native == web
        else { throw Check.roundTrip }
        print("PASS one-account journal matches Swift decisions, rules, groups and statuses")
    }

    private static func child(_ file: String, packet: Data, flags: [String] = []) throws -> Data {
        let script = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("tests/integration").appendingPathComponent(file)
        guard FileManager.default.fileExists(atPath: script.path) else { throw Check.setup }

        // No key in process arguments, files, environment, traces or logs.
        let input = Pipe(), output = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["node", script.path] + flags
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.environment = ["PATH": ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"]
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: packet)
        try input.fileHandleForWriting.close()
        let actual = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw Check.export }
        return actual
    }
}
