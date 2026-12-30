// Standalone Swift interoperability test. Creates both kinds of archive
// from invented data. Accepts no input paths, credentials or URLs.
import Foundation
import KonturCore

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
        print("PASS Swift → Web Crypto → CumulusDocument, exact JSON and two synthetic entries")
        print("PASS Swift → host snapshot → one encrypted rescue file → native and Web Crypto imports")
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
