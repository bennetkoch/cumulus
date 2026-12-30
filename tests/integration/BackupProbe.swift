// Standalone macOS interoperability test. Creates one personal archive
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
        let script = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("tests/integration/backup.mjs")
        guard FileManager.default.fileExists(atPath: script.path) else { throw Check.setup }

        // No key in process arguments, files, environment, traces or logs.
        let input = Pipe(), output = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["node", script.path, "--synthetic-interoperability"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.environment = ["PATH": ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"]
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: Data(key.code.utf8) + backup)
        try input.fileHandleForWriting.close()
        let actual = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw Check.export }
        let restored = try CumulusDocument.restoreJSON(actual)
        guard actual == expected, restored.note == document.note,
            restored.notebook.portfolio.count == 2,
            restored.notebook.portfolio.accounts.first?.id == id
        else { throw Check.roundTrip }
        print("PASS CryptoKit → Web Crypto → CumulusDocument, exact JSON and two synthetic entries")
    }
}
