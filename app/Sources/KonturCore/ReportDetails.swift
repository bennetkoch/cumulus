import Foundation

/// A read-only view of the existing report. No API session, raw source identifiers,
/// agent permissions, document files or instructions capable of executing a payment.
public struct ReportDetails: Codable, Equatable, Sendable {
    struct Balance: Codable, Equatable, Sendable {
        let binding, name, currency: String
        let amount: Int?
        let asOf: String?
    }
    struct Budget: Codable, Equatable, Sendable {
        let currency, category: String
        let limit: Int
        let month: String?
        let carry: Int?
        let confirmed: Bool?
    }
    struct Goal: Codable, Equatable, Sendable {
        let currency, name, due, asOf: String
        let target, saved: Int
    }
    struct Schedule: Codable, Equatable, Sendable {
        let binding, name, kind, frequency, next: String
        let end: String?
        let amount: Int
    }
    struct Asset: Codable, Equatable, Sendable {
        let name, kind, currency, asOf: String
        let amount: Int
    }
    struct ReceiptCounts: Codable, Equatable, Sendable {
        let documents, allocations, invalid, candidates, open: Int
    }

    let revision: SharedReport.Revision
    let balances: [Balance]
    let goals: [Goal]
    let budgets: [Budget]
    let recurring: [Schedule]
    let assets: [Asset]
    let categories: [String: String]
    let receipts: ReceiptCounts

    init(_ report: SharedReport, portfolio: Portfolio) throws {
        let body = report.body
        let local = portfolio.accounts
        guard local.count == body.accounts.count else { throw CumulusIssue.stale }
        var keys = [String:String]()
        var values = [Balance]()
        for (index, account) in body.accounts.enumerated() {
            guard let binding = local[index].binding, keys[account.id] == nil else { throw CumulusIssue.invalid }
            keys[account.id] = binding
            values.append(.init(binding: binding, name: account.name ?? local[index].label,
                                currency: account.currency, amount: account.balance, asOf: account.asOf))
        }
        revision = report.revision
        balances = values
        goals = body.plan.goals.map {
            .init(currency: $0.currency, name: $0.name, due: $0.due, asOf: $0.as_of, target: $0.target, saved: $0.saved)
        }
        budgets = body.plan.budgets.map {
            .init(currency: $0.currency, category: $0.category, limit: $0.limit, month: $0.month,
                  carry: $0.carry_in, confirmed: $0.carry_confirmed)
        }
        recurring = try body.plan.recurring.map {
            guard let key = keys[$0.account] else { throw CumulusIssue.stale }
            return Schedule(binding: key, name: $0.name, kind: $0.kind, frequency: $0.frequency,
                            next: $0.next, end: $0.end, amount: $0.amount)
        }
        assets = body.assets.map {
            .init(name: $0.name, kind: $0.kind, currency: $0.currency, asOf: $0.as_of, amount: $0.amount)
        }
        var labels = [String:String]()
        for entry in body.entries where !entry.category.isEmpty {
            let id = "s-" + Importer.digest([entry.account, entry.id])
            guard labels.updateValue(entry.category, forKey: id) == nil else { throw CumulusIssue.invalid }
        }
        categories = labels
        let r = body.receipts
        receipts = .init(documents: r.documents, allocations: r.allocations, invalid: r.invalid,
                         candidates: r.candidates, open: r.open)
    }

    /// Independently check imported backups and remote documents. Never trust a
    /// decoded attachment just because the surrounding notebook passed validation.
    func check(_ notebook: Notebook) throws {
        func clean(_ s: String) -> Bool {
            !s.isEmpty && s.utf8.count <= 512 && !s.unicodeScalars.contains {
                $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)
            }
        }
        func day(_ s: String) -> Bool { s.utf8.count == 10 && (try? Importer.day(s)) == s }
        func amount(_ n: Int) -> Bool { (-999_999_999_999_999...999_999_999_999_999).contains(n) }
        let accounts = notebook.portfolio.accounts
        let bindings = Set(balances.map(\.binding))
        let rows = Set(accounts.flatMap { $0.book.rows.map(\.id) })
        guard day(revision.day), revision.seq > 0, revision.base > 0, revision.edition >= 0,
            !balances.isEmpty, balances.count <= 24, bindings.count == balances.count,
            goals.count <= 1024, recurring.count <= 1024, budgets.count <= 2048, assets.count <= 64,
            balances.allSatisfy({ balance in
                clean(balance.name) && Data(base64Encoded: balance.binding)?.count == 32 &&
                (balance.amount.map(amount) ?? true) &&
                (balance.amount == nil || balance.asOf != nil) &&
                (balance.asOf.map { day($0) || SharedReport.timestamp($0) != nil } ?? true) &&
                accounts.contains { $0.binding == balance.binding && $0.book.origin == .workspace &&
                    $0.book.currency == balance.currency }
            }),
            goals.allSatisfy({ clean($0.name) && Importer.currencies.contains($0.currency) &&
                day($0.due) && day($0.asOf) && amount($0.target) && $0.target > 0 &&
                amount($0.saved) && $0.saved >= 0 }),
            budgets.allSatisfy({ clean($0.category) && Importer.currencies.contains($0.currency) &&
                $0.limit >= 0 && amount($0.limit) && ($0.carry.map(amount) ?? true) &&
                ($0.month.map { $0.utf8.count == 7 && day($0 + "-01") } ?? true) }),
            recurring.allSatisfy({ bindings.contains($0.binding) && clean($0.name) && clean($0.kind) &&
                clean($0.frequency) && day($0.next) && ($0.end.map(day) ?? true) && amount($0.amount) }),
            assets.allSatisfy({ clean($0.name) && clean($0.kind) && Importer.currencies.contains($0.currency) &&
                day($0.asOf) && amount($0.amount) && $0.amount >= 0 }),
            categories.count <= 12000,
            categories.allSatisfy({ $0.key.hasPrefix("s-") && rows.contains($0.key) && clean($0.value) }),
            [receipts.documents, receipts.allocations, receipts.open, receipts.invalid, receipts.candidates]
                .allSatisfy({ (0...10_000_000).contains($0) })
        else { throw CumulusIssue.invalid }
    }
}
