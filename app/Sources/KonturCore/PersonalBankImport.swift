import Foundation

#if os(macOS)
/// The UI can keep a short-lived preview. It contains neither a PEM nor an
/// API session identifier and can be committed only to the reviewed revision.
public struct PersonalBankImport: Sendable {
    public let document: CumulusDocument
    public let accountID: UUID
    public let label: String
    public let added: Int
    public let newAccount: Bool
    public let expected: UUID?

    public init(book: Book, binding: String, current: CumulusDocument?, version: UUID?,
                refreshOnly: UUID? = nil) throws {
        guard book.origin == .enable, !book.rows.isEmpty, book.rows.count <= 12_000,
              book.rows.allSatisfy({ $0.kind != .pending && ($0.id.hasPrefix("n-") || $0.id.hasPrefix("r-")) }),
              Set(book.rows.map(\.id)).count == book.rows.count,
              Data(base64Encoded: binding)?.count == 32 else { throw CumulusIssue.invalid }
        expected = version
        var doc: CumulusDocument
        if let current {
            _ = try current.validated()
            let accounts = current.notebook.portfolio.accounts
            let found = accounts.filter { $0.recognizes(binding) }
            guard found.count <= 1 else { throw CumulusIssue.account }
            // Never mix the paired service with another, independent collector.
            guard !accounts.contains(where: { $0.linked && $0.book.origin == .workspace })
            else { throw CumulusIssue.account }
            doc = current
            if let existing = found.first {
                guard existing.book.origin == .enable, existing.book.currency == book.currency,
                      refreshOnly == nil || refreshOnly == existing.id else { throw CumulusIssue.account }
                if refreshOnly != nil {
                    let prior = Dictionary(uniqueKeysWithValues: existing.book.rows.map { ($0.id, $0) })
                    let received = Set(book.rows.map(\.id))
                    let seen = Set(existing.book.rows.map { Importer.digest([$0.date, String($0.amount), $0.normalized]) })
                    // Compare the entire requested window, including the days
                    // before the first row the bank chose to return this time.
                    let start = Book.shift(book.lastMonth, -5)
                    guard !start.isEmpty, book.lastMonth >= existing.book.lastMonth,
                          existing.book.rows.allSatisfy({ $0.date < start + "-01" || received.contains($0.id) }),
                          book.rows.allSatisfy({ row in
                              if let previous = prior[row.id] { return previous == row }
                              return row.id.hasPrefix("r-") && !seen.contains(Importer.digest(
                                  [row.date, String(row.amount), row.normalized]))
                          }) else { throw CumulusIssue.stale }
                }
                accountID = existing.id
                label = existing.label
                newAccount = false
                try doc.notebook.portfolio.merge(book, into: existing.id, binding: binding)
                added = doc.notebook.portfolio.count - current.notebook.portfolio.count
                if added == 0 { doc = current }
            } else {
                guard refreshOnly == nil else { throw CumulusIssue.account }
                let taken = Set(accounts.map { Cluster.normalized($0.label) })
                guard let name = (1...25).map({ "Bank \($0)" }).first(where: { !taken.contains(Cluster.normalized($0)) })
                else { throw CumulusIssue.account }
                label = name
                accountID = try doc.notebook.portfolio.add(book, name: name, binding: binding)
                newAccount = true
                added = book.rows.count
                try doc.notebook.select(book.currency, account: accountID)
            }
        } else {
            guard refreshOnly == nil else { throw CumulusIssue.account }
            var notebook = Notebook(book, binding: binding)
            label = "Bank 1"
            accountID = notebook.portfolio.accounts[0].id
            try notebook.portfolio.rename(accountID, label)
            doc = CumulusDocument(notebook)
            newAccount = true
            added = book.rows.count
        }
        if added > 0 { doc.updated = Date() }
        _ = try doc.exportJSON()
        document = doc
    }
}

/// Session-only timer. No background daemon, credential file or retry loop.
/// Reopening, changing the destination or locking needs new authorization.
public struct BankRefreshWindow: Sendable {
    public let end: Date
    public private(set) var next: Date
    public init(start: Date, consentEnds: Date) {
        end = min(start.addingTimeInterval(24 * 3600), consentEnds)
        next = start.addingTimeInterval(8 * 3600)
    }
    public mutating func take(_ now: Date) -> Bool {
        guard now >= next, now < end else { return false }
        next = now.addingTimeInterval(8 * 3600)
        return true
    }
}
#endif
