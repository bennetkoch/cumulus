import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension CumulusDocument {
    public static func amount(_ input: String) throws -> Int {
        let value = try Importer.number(input)
        guard (1...100_000_000_000).contains(value) else { throw CumulusIssue.invalid }
        return value
    }
    public func sheetCSV() throws -> Data {
        _ = try validated()
        func field(_ value: String) -> String {
            // Spreadsheet apps can discard invisible prefixes or normalize
            // full-width punctuation before recognising a formula.
            let cleaned = value.replacingOccurrences(
                of: #"[\p{C}\p{Zl}\p{Zp}]"#, with: " ", options: .regularExpression)
            let start = cleaned.precomposedStringWithCompatibilityMapping
                .trimmingCharacters(in: .whitespacesAndNewlines).first
            let safe = (start.map { "=+-@".contains($0) } == true ? "'" : "") + cleaned
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var rows = ["account,date,currency,amount_minor,merchant,kind,category"]
        for account in notebook.portfolio.accounts {
            for r in account.resolved {
                rows.append(
                    [
                        field(account.label), r.date, account.book.currency, String(r.amount), field(r.merchant),
                        r.kind.rawValue, r.category.rawValue,
                    ].joined(separator: ","))
            }
        }
        return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
    }
}
private struct PortableFile: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    let bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, data.count <= RecoveryKey.maxPortableBytes else {
            throw CumulusIssue.invalid
        }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}
public struct CumulusFiles: View {
    @ObservedObject var model: CumulusController
    let export: Bool
    @Environment(\.konturPalette) private var skin
    @State private var importing = false
    @State private var exporting = false
    @State private var confirm = false
    @State private var category = 0
    @State private var journalAccount: UUID?
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var file: PortableFile?
    @State private var pending: Data?
    @State private var accepted: CumulusDocument?
    @State private var raw: Book?
    @State private var target: UUID?
    @State private var label = ""
    @State private var pass = ""
    @State private var tempKey = ""
    @State private var last = ""
    @State private var notice: String?
    @State private var sourceTitle = ""
    @State private var reading = false
    public init(model: CumulusController, export: Bool) {
        self.model = model
        self.export = export
    }
    private var fileName: String {
        switch category {
        case 0: "Cumulus.cumulus"
        case 1: "Cumulus.json"
        case 2: "Cumulus.csv"
        default: "Cumulus-Journal.json"
        }
    }
    private var fileType: UTType {
        switch category {
        case 0: UTType(filenameExtension: "cumulus") ?? .data
        case 2: .commaSeparatedText
        default: .json
        }
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            if export { exports } else { imports }
            if let notice { Text(notice).font(.footnote).fixedSize(horizontal: false, vertical: true) }
            if model.working || reading { ProgressView() }
        }.disabled(model.working || reading || model.locked)
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                guard case .success(let url) = result else { return }
                read(url)
            }
            .fileExporter(isPresented: $exporting, document: file, contentType: fileType, defaultFilename: fileName)
        { result in
            file = nil
            if case .success = result {
                notice = cm("Export saved.", "Export gespeichert.")
                tempKey = ""
                last = ""
            } else {
                notice = cm("Export canceled.", "Export abgebrochen.")
            }
        }
            .alert(
                cm("Check your data", "Daten prüfen"), isPresented: $confirm
            ) {
                if export {
                    Button(cm("Save an unencrypted file", "Unverschlüsselte Datei sichern"), role: .destructive) {
                        save()
                    }
                } else {
                    Button(cm("Replace local workspace", "Lokalen Bereich ersetzen"), role: .destructive) {
                        commit()
                    }
                }
                Button(cm("Cancel", "Abbrechen"), role: .cancel) {}
            } message: {
                Text(
                    export
                        ? cm(
                            "Anyone with the file can read it. Store it privately.",
                            "Jeder mit Zugriff auf die Datei kann sie lesen. Bewahre sie sicher auf.")
                        : cm(
                            "Make a backup first. Sync may also update your other devices.",
                            "Lege vorher ein Backup an. Änderungen können auf andere Geräte übertragen werden."))
            }
            .onDisappear { forgetSelection() }
            .onChange(of: model.locked) { _, locked in
                if locked {
                    forgetSelection()
                    exporting = false
                    importing = false
                }
            }
    }
    private func forgetSelection() {
        clear()
        tempKey = ""
        last = ""
        journalAccount = nil
        confirm = false
        file = nil
    }
    private var formatPicker: some View {
        Picker(cm("Format", "Format"), selection: $category) {
            Text(cm("Backup", "Sicherung")).tag(0)
            Text("JSON").tag(1)
            Text("CSV").tag(2)
            Text("Journal").tag(3)
        }.onChange(of: category) { _, _ in
            tempKey = ""
            last = ""
            journalAccount = nil
            notice = nil
        }
    }
    private var exports: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(cm("Take your data with you", "Deine Daten mitnehmen"), systemImage: "square.and.arrow.up").font(
                .headline)
            if textSize > .large {
                formatPicker.pickerStyle(.menu)
            } else {
                formatPicker.pickerStyle(.segmented)
            }
            if category == 0 {
                Text(
                    cm(
                        "Restore all accounts, entries, decisions and plans on either device. Keep this backup key separate from the file.",
                        "Stelle Konten, Buchungen, Entscheidungen und Pläne auf beiden Geräten wieder her. Verwahre den Sicherungsschlüssel getrennt von der Datei."
                    ))
                if tempKey.isEmpty {
                    Button(cm("Create a backup key", "Sicherungsschlüssel erstellen")) {
                        tempKey = RecoveryKey().code
                    }
                } else {
                    Text(tempKey).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                        .privacySensitive()
                    Button(cm("Copy key for 60 seconds", "Schlüssel für 60 Sekunden kopieren")) {
                        LocalPasteboard.copy(tempKey)
                    }
                    SecureField(
                        cm("Confirm the last six characters", "Letzte sechs Zeichen bestätigen"), text: $last
                    ).cloudInput()
                    Button(cm("Save encrypted backup", "Verschlüsselte Sicherung speichern")) { save() }
                        .disabled(last != String(tempKey.suffix(6))).cloudPrimary()
                }
            } else if category == 3 {
                journalExport
            } else {
                Text(
                    category == 1
                        ? cm(
                            "A readable copy of your complete workspace for migration.",
                            "Lesbare Kopie des vollständigen Bereichs zum Umziehen.")
                        : cm(
                            "Transactions for spreadsheets, in minor currency units. Use JSON or Backup to restore plans.",
                            "Buchungen für Tabellen in der kleinsten Währungseinheit. Für Pläne nutze JSON oder Sicherung."
                        ))
                Button(cm("Export file", "Datei exportieren")) { confirm = true }.cloudPrimary()
            }
        }.cloudSurface()
    }
    private var journalExport: some View {
        let eligible = (model.document?.notebook.scoped.accounts ?? []).filter { !$0.book.rows.isEmpty }
        let selected = eligible.first { $0.id == journalAccount }
        return VStack(alignment: .leading, spacing: 10) {
            Text(cm(
                "Open one account in the offline reader. The file keeps dates, amounts, currency, categories and status. It excludes account and merchant names, notes and plans.",
                "Öffne ein Konto im Offline-Leser. Die Datei enthält Datum, Betrag, Währung, Kategorie und Status. Konto- und Händlernamen, Notizen und Pläne sind nicht enthalten."
            )).fixedSize(horizontal: false, vertical: true)
            if eligible.isEmpty {
                Text(cm("Add entries first.", "Füge zuerst Buchungen hinzu.")).font(.footnote)
            } else {
                Picker(cm("Account", "Konto"), selection: $journalAccount) {
                    Text(cm("Choose an account", "Konto wählen")).tag(UUID?.none)
                    ForEach(eligible) { item in
                        Text(verbatim: item.label + " · " + item.book.currency).tag(Optional(item.id))
                    }
                }.pickerStyle(.menu).accessibilityIdentifier("journal-account")
                if let selected {
                    let count = selected.book.rows.count
                    let unit = count == 1 ? cm("entry", "Buchung") : cm("entries", "Buchungen")
                    Text("\(count) " + unit + " · " + selected.book.currency)
                        .font(.subheadline.weight(.medium)).accessibilityIdentifier("journal-count")
                }
                Button(cm("Export journal", "Journal exportieren")) { confirm = true }
                    .cloudPrimary().controlSize(.large).disabled(selected == nil)
                    .accessibilityIdentifier("journal-save")
            }
        }
    }

    private var imports: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label(
                cm("Import or restore", "Importieren oder wiederherstellen"), systemImage: "square.and.arrow.down"
            ).font(.headline)
            Text(
                cm(
                    "Choose a Cumulus backup, workspace JSON, CSV, TSV, camt.053 or a supported bank export.",
                    "Wähle eine Cumulus-Sicherung, Bereichs-JSON, CSV, TSV, camt.053 oder einen unterstützten Bankexport."
                )
            )
            .font(.subheadline).foregroundStyle(skin.quiet)
            Button(cm("Choose file", "Datei auswählen")) {
                clear()
                importing = true
            }.controlSize(.large).buttonStyle(.bordered)
            if let pending {
                if pending.starts(with: RecoveryKey.rescueMagic) {
                    Text(
                        cm(
                            "Server recovery file. Use the original sync key. Restoring an older version can replace more recent changes.",
                            "Server-Sicherung. Verwende den ursprünglichen Sync-Schlüssel. Eine ältere Version kann neuere Änderungen ersetzen."
                        )
                    ).font(.footnote)
                }
                SecureField(
                    pending.starts(with: RecoveryKey.rescueMagic)
                        ? cm("Recovery key", "Wiederherstellungsschlüssel")
                        : cm("Backup key", "Sicherungsschlüssel"), text: $pass
                ).cloudInput()
                Button(cm("Check backup", "Sicherung prüfen")) {
                    do {
                        accepted = try RecoveryKey(code: pass).open(pending)
                        self.pending = nil
                        pass = ""
                        notice = nil
                    } catch { notice = CumulusIssue.wrongKey.text }
                }
            }
            if let raw {
                Text("\(raw.rows.count) " + cm("entries", "Buchungen") + " · " + raw.currency).font(.headline)
                if let existing = model.document {
                    Picker(cm("Destination", "Ziel"), selection: $target) {
                        Text(cm("New account", "Neues Konto")).tag(UUID?.none)
                        ForEach(
                            existing.notebook.portfolio.accounts.filter {
                                $0.book.origin == raw.origin && $0.book.currency == raw.currency
                            }
                        ) {
                            Text($0.label).tag(Optional($0.id))
                        }
                    }
                }
                if target == nil { TextField(cm("Account name", "Kontoname"), text: $label).cloudInput() }
                Button(cm("Import entries", "Buchungen importieren")) {
                    do {
                        var result: CumulusDocument
                        if var current = model.document {
                            if let target {
                                try current.notebook.portfolio.merge(raw, into: target)
                                try current.notebook.select(raw.currency, account: target)
                            } else {
                                let id = try current.notebook.portfolio.add(raw, name: label)
                                try current.notebook.select(raw.currency, account: id)
                            }
                            current.updated = Date()
                            result = current
                        } else {
                            var notebook = Notebook(raw)
                            try notebook.portfolio.rename(notebook.portfolio.accounts[0].id, label)
                            result = CumulusDocument(notebook)
                        }
                        accepted = result
                        commit()
                    } catch {
                        notice = cm(
                            "Check the account name, format and possible overlaps. No entries changed.",
                            "Prüfe Kontonamen, Format und mögliche Überschneidungen. Keine Buchungen geändert.")
                    }
                }.cloudPrimary().disabled(target == nil && label.trimmingCharacters(in: .whitespaces).isEmpty)
            } else if let accepted {
                Text(cm("Ready to restore", "Bereit zum Wiederherstellen")).font(.subheadline.weight(.semibold))
                Text(
                    "\(accepted.notebook.portfolio.accounts.count) " + cm("accounts", "Konten")
                        + " · \(accepted.notebook.portfolio.count) " + cm("entries", "Buchungen"))
                Button(cm("Restore workspace", "Bereich wiederherstellen")) {
                    if model.document != nil { confirm = true } else { commit() }
                }.cloudPrimary()
            }
        }.cloudSurface()
    }
    private func read(_ url: URL) {
        reading = true
        Task {
            defer { reading = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    let opened = url.startAccessingSecurityScopedResource()
                    defer { if opened { url.stopAccessingSecurityScopedResource() } }
                    let values = try url.resourceValues(forKeys: [
                        .isSymbolicLinkKey, .fileSizeKey, .isRegularFileKey,
                    ])
                    guard values.isRegularFile == true, values.isSymbolicLink != true,
                        let size = values.fileSize, size <= RecoveryKey.maxPortableBytes
                    else { throw CumulusIssue.tooLarge }
                    let input = try FileHandle(forReadingFrom: url)
                    defer { try? input.close() }
                    guard let bytes = try input.read(upToCount: RecoveryKey.maxPortableBytes + 1),
                        bytes.count <= RecoveryKey.maxPortableBytes
                    else { throw CumulusIssue.tooLarge }
                    return bytes
                }.value
                guard !model.locked else { return }
                if data.starts(with: Data("CUMULUS1".utf8)) || data.starts(with: RecoveryKey.rescueMagic) {
                    pending = data
                    return
                }
                guard data.count <= CumulusDocument.maxBytes else { throw CumulusIssue.tooLarge }
                if let doc = try? CumulusDocument.restoreJSON(data) {
                    accepted = doc
                    return
                }
                raw = try Importer.parse(data, through: Book.shift(Book.previousMonth, 1))
                label =
                    cm("Account ", "Konto ") + String((model.document?.notebook.portfolio.accounts.count ?? 0) + 1)
            } catch {
                notice = cm(
                    "Check the file and currency. CSV needs date, amount, currency and merchant columns.",
                    "Prüfe Datei und Währung. CSV braucht die Spalten date, amount, currency und merchant.")
            }
        }
    }
    private func commit() {
        guard let doc = accepted else { return }
        Task {
            if await model.replace(with: doc) {
                clear()
                notice = cm("Saved on this device.", "Auf diesem Gerät gesichert.")
            } else {
                notice = model.issue?.text ?? CumulusIssue.unavailable.text
            }
        }
    }
    private func clear() {
        raw = nil
        accepted = nil
        pending = nil
        pass = ""
        target = nil
        label = ""
        notice = nil
    }
    private func save() {
        guard !model.locked, let data = model.document else {
            notice = CumulusIssue.empty.text
            return
        }
        do {
            let bytes: Data
            switch category {
            case 0: bytes = try RecoveryKey(code: tempKey).archive(data)
            case 1: bytes = try data.exportJSON()
            case 2: bytes = try data.sheetCSV()
            case 3:
                guard let journalAccount else { throw CumulusIssue.invalid }
                let day = String(Date().ISO8601Format().prefix(10))
                bytes = try Journal.personal(data, account: journalAccount, asOf: day)
            default: throw CumulusIssue.invalid
            }
            file = PortableFile(bytes)
            exporting = true
        } catch { notice = CumulusIssue.backup.text }
    }
}
