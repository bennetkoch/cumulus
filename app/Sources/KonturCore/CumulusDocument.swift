import CryptoKit
import Foundation

/// Portable financial data. No fields for sessions, bank consents or server
/// credentials. Labels and user-entered text may still contain sensitive data.
public struct CumulusDocument: Codable, Sendable {
    // Old clients must fail closed instead of silently resaving a synced
    // document without its dashboards. Legacy files stay at v1 until a write.
    public private(set) var format: Int
    public private(set) var reportDetails: ReportDetails? {
        didSet { format = documentFormat }
    }
    private var documentFormat: Int { reportDetails != nil ? 3 : (notebook.boardArchive == nil ? 1 : 2) }
    public var notebook: Notebook {
        didSet { format = documentFormat }
    }
    public var note: String
    public var updated: Date
    public init(_ notebook: Notebook, note: String = "", updated: Date = Date()) {
        self.format = notebook.boardArchive == nil ? 1 : 2
        self.notebook = notebook
        self.note = note
        self.updated = updated
    }
    public static let maxBytes = 6_000_000
    public var isExample: Bool { notebook.portfolio.isDemo }
    public static func empty(name: String = "Personal", currency: String = "EUR") throws -> Self {
        guard Importer.currencies.contains(currency) else { throw CumulusIssue.invalid }
        var n = Notebook(
            Book(origin: .workspace, currency: currency, rows: [], duplicates: 0, lastMonth: Book.previousMonth))
        try n.portfolio.rename(n.portfolio.accounts[0].id, name)
        return Self(n)
    }
    /// Explicit local copy from an already open owner report. Never registers
    /// the new device against the original service or copies its access grants.
    public static func importing(_ report: SharedReport, profile: String? = nil, includeDetails: Bool = false) throws -> Self {
        guard !includeDetails || profile != nil else { throw CumulusIssue.account }
        func binding(_ id: String) throws -> String {
            // A legacy copy without a profile remains usable, but cannot be
            // silently rebound to a connected owner or a different device.
            guard let profile else { return Importer.digest(["shared", id]) }
            guard profile.utf8.count == 64, profile.utf8.allSatisfy({
                (48...57).contains($0) || (97...102).contains($0)
            }) else { throw CumulusIssue.invalid }
            return Importer.digest(["cumulus-owner-copy-2", profile, id])
        }
        var output: Notebook?
        let accounts = report.body.accounts
        guard (1...24).contains(accounts.count),
            Set(accounts.map(\.id)).count == accounts.count,
            Set(report.body.entries.map(\.account)).isSubset(of: Set(accounts.map(\.id)))
        else { throw CumulusIssue.invalid }
        for (index, account) in accounts.enumerated() {
            let source = report.body.entries.filter { $0.account == account.id }
            guard source.allSatisfy({ $0.currency == account.currency }) else { throw CumulusIssue.invalid }
            let rows = source.map { item -> Entry in
                let type: Movement
                if item.status == "pending" {
                    type = .pending
                } else if item.status == "review" {
                    type = .review
                } else {
                    type = Movement(rawValue: item.kind) ?? .transfer
                }
                return Entry(
                    id: "s-" + Importer.digest([item.account, item.id]), date: item.date,
                    amount: item.amount, merchant: item.merchant, category: SharedReport.bucket(item.label),
                    kind: type, resolvable: type != .pending)
            }
            let book = Book(
                origin: .workspace, currency: account.currency, rows: rows, duplicates: 0,
                lastMonth: Book.shift(report.month, -1))
            let label = "Account \(index + 1)"
            if var next = output {
                let id = try next.portfolio.add(
                    book, name: label, binding: binding(account.id))
                if let name = account.name { try? next.portfolio.rename(id, name) }
                output = next
            } else {
                var next = Notebook(book, binding: try binding(account.id))
                try next.portfolio.rename(next.portfolio.accounts[0].id, label)
                if let name = account.name { try? next.portfolio.rename(next.portfolio.accounts[0].id, name) }
                output = next
            }
        }
        guard let n = output, n.portfolio.count == report.body.entries.count else { throw CumulusIssue.invalid }
        var copy = Self(n)
        if includeDetails { copy.reportDetails = try ReportDetails(report, portfolio: n.portfolio) }
        return try copy.validated()
    }
    public struct ReportChanges: Sendable, Equatable {
        public let added: Int
        public let settled: Int
        public var detailsChanged = false
        public var isEmpty: Bool { added == 0 && settled == 0 && !detailsChanged }
    }

    /// Build a local candidate only. Never fetch, upload or join the owner
    /// service here. A confirmation passes only counts and a checked revision.
    /// The caller recomputes from the open report when saving.
    public func updating(from report: SharedReport, profile: String, includeDetails: Bool = false) throws
        -> (document: Self, changes: ReportChanges) {
        try mergingOwnerSnapshot(Self.importing(report, profile: profile,
            includeDetails: reportDetails != nil || includeDetails))
    }

    func mergingOwnerSnapshot(_ incoming: Self, unattended: Bool = false) throws -> (document: Self, changes: ReportChanges) {
        _ = try validated()
        _ = try incoming.validated()
        let old = notebook.portfolio.accounts
        let fresh = incoming.notebook.portfolio.accounts
        guard old.count == fresh.count else { throw CumulusIssue.stale }
        var matched = Set<UUID>()
        var candidate = self
        var added = 0, settled = 0
        for source in fresh {
            guard let key = source.binding, let account = old.first(where: { $0.recognizes(key) }),
                  matched.insert(account.id).inserted, source.book.currency == account.book.currency,
                  source.book.origin == .workspace, account.book.origin == .workspace,
                  source.book.lastMonth >= account.book.lastMonth,
                  source.book.rows.allSatisfy({ $0.id.hasPrefix("s-") })
            else { throw CumulusIssue.stale }

            let prior = account.book.rows
            let byID = Dictionary(uniqueKeysWithValues: source.book.rows.map { ($0.id, $0) })
            let known = Set(prior.map(\.id))
            var manual = Set<String>()
            func dayAmount(_ row: Entry) -> String { row.date + ":" + String(row.amount) }
            for row in prior {
                if row.id.hasPrefix("m-") { manual.insert(dayAmount(row)); continue }
                guard let next = byID[row.id] else { throw CumulusIssue.stale }
                if next != row {
                    guard row.kind == .pending, next.kind != .pending else { throw CumulusIssue.stale }
                    if unattended {
                        guard row.amount == next.amount, row.normalized == next.normalized,
                              next.kind != .review else { throw CumulusIssue.stale }
                    }
                    settled += 1
                }
            }
            for row in source.book.rows where !known.contains(row.id) {
                guard !manual.contains(dayAmount(row)) else { throw CumulusIssue.stale }
                added += 1
            }
            try candidate.notebook.portfolio.merge(source.book, into: account.id, binding: key)
        }
        if let prior = reportDetails {
            guard let next = incoming.reportDetails,
                  next.revision.seq >= prior.revision.seq, next.revision.base >= prior.revision.base,
                  next.revision.edition >= prior.revision.edition, next.revision.day >= prior.revision.day,
                  next.revision != prior.revision || next == prior else { throw CumulusIssue.stale }
        } else if unattended && incoming.reportDetails != nil {
            throw CumulusIssue.account
        }
        let changed = incoming.reportDetails != reportDetails
        candidate.reportDetails = incoming.reportDetails
        let changes = ReportChanges(added: added, settled: settled, detailsChanged: changed)
        if changes.isEmpty { return (self, changes) }
        guard candidate.notebook.portfolio.count == notebook.portfolio.count + added,
              candidate.notebook.boardArchive == notebook.boardArchive,
              candidate.notebook.boardMembers == notebook.boardMembers
        else { throw CumulusIssue.stale }
        candidate.updated = Date()
        _ = try candidate.exportJSON()
        return (candidate, changes)
    }
    public func validated(allowExample: Bool = false) throws -> Self {
        let accounts = notebook.portfolio.accounts
        let all = Set(accounts.map(\.id))
        guard format == documentFormat, reportDetails == nil || !isExample,
            note.utf8.count <= 4096, (1...24).contains(accounts.count),
            all.count == accounts.count, notebook.portfolio.count <= 12_000,
            allowExample || !isExample, accounts.allSatisfy({ $0.book.isDemo == isExample }),
            !notebook.scoped.selected(notebook.currency, account: notebook.account).isEmpty,
            notebook.members?.isSubset(of: all) ?? true, notebook.validForTransfer
        else {
            throw CumulusIssue.invalid
        }
        for account in accounts {
            let b = account.book
            guard Importer.currencies.contains(b.currency), !b.lastMonth.isEmpty,
                b.lastMonth == Book.shift(b.lastMonth, 0),
                b.lastMonth.utf8.count == 7, (0...10_000_000).contains(b.duplicates),
                Set(b.rows.map(\.id)).count == b.rows.count, account.validForTransfer
            else { throw CumulusIssue.invalid }
            for row in b.rows {
                guard !row.id.isEmpty, row.id.utf8.count <= 256, row.merchant.utf8.count <= 512,
                    (-100_000_000_000...100_000_000_000).contains(row.amount),
                    row.date.utf8.count == 10, (try? Importer.day(row.date)) == row.date,
                    !row.merchant.unicodeScalars.contains(where: {
                        $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)
                    }),
                    !row.id.unicodeScalars.contains(where: {
                        $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)
                    })
                else { throw CumulusIssue.invalid }
            }
        }
        try reportDetails?.check(notebook)
        return self
    }
    public func exportJSON() throws -> Data {
        _ = try validated()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let bytes = try encoder.encode(self)
        guard bytes.count <= Self.maxBytes else { throw CumulusIssue.tooLarge }
        return bytes
    }
    static func fromJSON(_ data: Data) throws -> Self {
        guard data.count <= maxBytes else { throw CumulusIssue.tooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Self.self, from: data).validated()
    }
    public static func restoreJSON(_ data: Data) throws -> Self { try fromJSON(data) }

    public mutating func addEntry(
        account: UUID, day: String, name: String, amount: Int, kind: Movement, category: Cluster
    ) throws {
        guard !isExample, kind != .review && kind != .pending, (1...100_000_000_000).contains(amount.magnitude),
            kind != .purchase || amount < 0, ![Movement.income, .refund].contains(kind) || amount > 0,
            try Importer.day(day) == day
        else { throw CumulusIssue.invalid }
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, label.utf8.count <= 512,
            !label.unicodeScalars.contains(where: {
                CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl
            })
        else { throw CumulusIssue.invalid }
        let row = Entry(
            id: "m-" + UUID().uuidString.lowercased(), date: day, amount: amount,
            merchant: label, category: category, kind: kind)
        try notebook.portfolio.appendManual(row, to: account)
        updated = Date()
    }
    public mutating func removeEntry(_ id: String) throws {
        guard !isExample else { throw CumulusIssue.invalid }
        try notebook.portfolio.removeManual(id)
        updated = Date()
    }
    public mutating func addAccount(name: String, currency: String) throws {
        guard Importer.currencies.contains(currency) else { throw CumulusIssue.invalid }
        let book = Book(
            origin: .workspace, currency: currency, rows: [], duplicates: 0, lastMonth: Book.previousMonth)
        let id = try notebook.portfolio.add(book, name: name)
        try notebook.select(currency, account: id)
        updated = Date()
    }
}

public enum CumulusIssue: Error, Equatable, Sendable {
    case endpoint, credential, invalid, locked, conflict, tooLarge, stale, offline, noAccess, expired
    case wrongKey, noKey, incompatible, account, noCloud, email, code, throttled, rate, pending
    case receipt, unavailable, backup, empty, disconnected, cancelled
}

/// Recovery material is random, never derived from an email address, PIN or cloud password.
public struct RecoveryKey: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let raw: SymmetricKey
    public init() { raw = SymmetricKey(size: .bits256) }
    public init(code: String) throws {
        let s = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix("CMK1-"), s.utf8.count == 48,
            let bytes = Data(
                base64Encoded: String(s.dropFirst(5)).replacingOccurrences(of: "-", with: "+")
                    .replacingOccurrences(of: "_", with: "/") + "="), bytes.count == 32
        else { throw CumulusIssue.noKey }
        raw = SymmetricKey(data: bytes)
        guard s == self.code else { throw CumulusIssue.noKey }
    }
    public var code: String {
        "CMK1-"
            + raw.withUnsafeBytes { Data($0) }.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    public var description: String { "<Cumulus recovery key>" }
    public var debugDescription: String { description }
    public func archive(_ document: CumulusDocument) throws -> Data {
        let header = Data("CUMULUS1".utf8)
        let clear = try document.exportJSON()
        guard let sealed = try AES.GCM.seal(clear, using: raw, authenticating: header).combined else {
            throw CumulusIssue.backup
        }
        return header + sealed
    }
    // Recovery exports from the operator still carry the original CM1
    // ciphertext. Parsing the AAD never creates a connection or restores a
    // session. Only the user's sync key can open this single workspace.
    static let rescueMagic = Data("CMRESC01".utf8)
    static let maxPortableBytes = CumulusDocument.maxBytes + 768
    private func rescue(_ data: Data) throws -> CumulusDocument {
        guard data.count >= 40, data.count <= Self.maxPortableBytes else { throw CumulusIssue.backup }
        let count = data.dropFirst(8).prefix(4).reduce(0) { $0 * 256 + Int($1) }
        guard (1...640).contains(count), data.count >= count + 40 else { throw CumulusIssue.backup }
        let header = Data(data.dropFirst(12).prefix(count))
        guard let encoded = String(data: header, encoding: .utf8) else { throw CumulusIssue.backup }
        let fields = encoded.components(separatedBy: "\n")
        guard fields.count == 6, fields[0] == "CM1", fields[1].utf8.count < 320,
            fields[1].range(
                of: #"^https://[a-z0-9][a-z0-9.-]*\.[a-z0-9-]+(:[1-9][0-9]{0,4})?\z"#, options: .regularExpression)
                != nil,
            [2, 3, 5].allSatisfy({ UUID(uuidString: fields[$0])?.uuidString == fields[$0] }),
            let revision = Int(fields[4]), (1...9_007_199_254_740_991).contains(revision),
            String(revision) == fields[4]
        else { throw CumulusIssue.backup }
        let sealed = Data(data.dropFirst(12 + count))
        guard let clear = try? AES.GCM.open(.init(combined: sealed), using: raw, authenticating: header)
        else { throw CumulusIssue.wrongKey }
        return try CumulusDocument.fromJSON(clear)
    }
    public func open(_ data: Data) throws -> CumulusDocument {
        if data.starts(with: Self.rescueMagic) { return try rescue(data) }
        let header = Data("CUMULUS1".utf8)
        guard data.starts(with: header), data.count <= CumulusDocument.maxBytes + 36 else {
            throw CumulusIssue.backup
        }
        guard
            let clear = try? AES.GCM.open(
                .init(combined: Data(data.dropFirst(8))), using: raw, authenticating: header)
        else { throw CumulusIssue.wrongKey }
        return try CumulusDocument.fromJSON(clear)
    }
}
