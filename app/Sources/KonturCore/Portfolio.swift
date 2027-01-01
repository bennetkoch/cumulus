import Foundation

public enum PortfolioIssue: String, LocalizedError {
    case unknown = "Bitte ein vorhandenes Konto wählen."
    case demo = "Beispiele und eigene Konten bleiben getrennt."
    case label = "Bitte einen eindeutigen Kontonamen mit bis zu 48 Zeichen eingeben."
    case duplicate = "Dieser Auszug gehört möglicherweise zu einem vorhandenen Konto. Bitte dort ergänzen."
    case ambiguous =
        "Mögliche Überschneidung ohne einheitliche Buchungs-IDs. Wähle einen anschließenden Zeitraum oder Dateien mit stabilen IDs."
    case limit = "Pro Arbeitsbereich sind bis zu 24 Konten und insgesamt 12.000 Buchungen möglich."
    case source = "Für dieses Konto bitte beim bisherigen Datenformat und Bankzugang bleiben."
    case locked = "Datum, Status oder Richtung sind unbestätigt. Bitte die Quelle prüfen."
    case history = "Für diese Auswahl fehlen noch Daten."
    case incomplete = "Der Monat ist noch offen, unvollständig oder enthält ungeklärte Umsätze."
    case pinned = "Für diesen Monat und diese Konten ist bereits ein Plan hinterlegt."
    public var errorDescription: String? { rawValue }
}

public struct Account: Identifiable, Codable, Sendable {
    public let id: UUID
    public fileprivate(set) var label: String
    // Only a one-way fingerprint of the binding. Never an account number or a consent.
    let binding: String?
    public var linked: Bool { binding != nil }
    public fileprivate(set) var book: Book
    fileprivate var groups = [String: Cluster]()
    fileprivate var decisions = [String: Decision]()
    fileprivate var rules = [String: Decision]()
    fileprivate func match(_ r: Entry) -> String? {
        guard r.kind == .review, r.resolvable, !r.normalized.isEmpty, r.id.hasPrefix("r-"), r.amount != 0 else {
            return nil
        }
        return (r.amount < 0 ? "out:" : "in:") + r.normalized
    }
    public var ruleCount: Int { rules.count }
    fileprivate struct Decision: Codable, Sendable {
        let movement: Movement
        let category: Cluster
    }
    public var resolved: [Entry] {
        book.rows.map { r in
            let choice = decisions[r.id] ?? (rules.isEmpty ? nil : match(r).flatMap { rules[$0] })
            return Entry(
                id: id.uuidString + ":" + r.id, date: r.date, amount: r.amount, merchant: r.merchant,
                category: choice?.category ?? (groups.isEmpty ? nil : groups[r.normalized]) ?? r.category,
                kind: choice?.movement ?? r.kind, resolvable: r.resolvable)
        }
    }
    public func recognizes(_ binding: String) -> Bool { self.binding == binding }
    // A batch of identical events on multiple days can be the same statement
    // exported again with reissued references. Refuse the batch, never collapse
    // distinct transactions just because their amount and day happen to match.
    private func rekeyedOverlap(_ incoming: Book, excludingExistingIDs: Bool) -> Bool {
        guard incoming.currency == book.currency, book.rows.count >= 3, incoming.rows.count >= 3 else { return false }
        let previous = Set(book.rows.map(\.id))
        struct Observation: Hashable {
            let date: String
            let amount: Int
            let name: String
            init(_ row: Entry) {
                date = row.date
                amount = row.amount
                name = row.normalized
            }
        }
        let observations = Set(book.rows.map(Observation.init))
        var hits = Set<Observation>()
        var dates = Set<String>()
        for row in incoming.rows where !excludingExistingIDs || !previous.contains(row.id) {
            let event = Observation(row)
            guard !event.name.isEmpty, event.amount != 0, observations.contains(event) else { continue }
            hits.insert(event)
            dates.insert(event.date)
            if hits.count >= 3, dates.count >= 2 { return true }
        }
        return false
    }
    fileprivate func overlaps(_ incoming: Book) -> Bool {
        guard incoming.currency == book.currency else { return false }
        // Two explicitly created, empty journals have no common transaction.
        // Keep all overlap checks for imports and populated accounts.
        if incoming.origin == .workspace, book.origin == .workspace,
           incoming.rows.isEmpty, book.rows.isEmpty { return false }
        let byID = Dictionary(uniqueKeysWithValues: book.rows.map { ($0.id, $0) })
        // Formats use different reference namespaces. The same day, merchant
        // and signed amount across formats needs a source decision even if
        // only one line overlaps. Never merge two equal purchases implicitly.
        if incoming.origin != book.origin {
            func event(_ r: Entry) -> String? {
                guard !r.normalized.isEmpty, r.amount != 0 else { return nil }
                return r.date + "|" + String(r.amount) + "|" + r.normalized
            }
            let known = Set(book.rows.compactMap(event))
            if incoming.rows.contains(where: { event($0).map(known.contains) == true }) { return true }
        }
        if incoming.rows.count == book.rows.count && incoming.rows.allSatisfy({ byID[$0.id] == $0 }) { return true }
        if incoming.rows.contains(where: { $0.id.hasPrefix("r-") && byID[$0.id] == $0 }) { return true }
        return rekeyedOverlap(incoming, excludingExistingIDs: false)
    }

    fileprivate func combined(with incoming: Book) throws -> Book {
        guard incoming.currency == book.currency else { throw ImportFailure.currency }
        guard incoming.origin == book.origin else { throw PortfolioIssue.source }
        if rekeyedOverlap(incoming, excludingExistingIDs: true) { throw PortfolioIssue.ambiguous }
        var result = book.rows
        let indexes = Dictionary(uniqueKeysWithValues: result.indices.map { (result[$0].id, $0) })
        var skipped = incoming.duplicates
        func key(_ row: Entry) -> String { row.date + "|" + String(row.amount) + "|" + row.normalized }
        let old = Dictionary(grouping: result, by: key)
        let next = Dictionary(grouping: incoming.rows, by: key)
        // Equal multisets are idempotent. Partial changes in an anonymous group
        // cannot be disambiguated by order or by the bank's date alone.
        for (k, group) in next {
            guard let prior = old[k], (group + prior).contains(where: { $0.id.hasPrefix("n-") }) else { continue }
            guard group.count == prior.count,
                group.allSatisfy({ row in indexes[row.id].map { result[$0] == row } == true })
            else {
                throw PortfolioIssue.ambiguous
            }
        }
        for row in incoming.rows {
            if let i = indexes[row.id] {
                if result[i] == row || row.kind == .pending && result[i].kind != .pending {
                    skipped += 1
                } else if result[i].kind == .pending && row.kind != .pending {
                    result[i] = row
                    skipped += 1
                } else {
                    throw ImportFailure.conflict
                }
            } else {
                result.append(row)
            }
        }
        return Book(
            origin: book.origin, currency: book.currency, rows: result, duplicates: skipped,
            lastMonth: max(incoming.lastMonth, book.lastMonth))
    }
}

/// Each account owns its own reference namespace. Category and type corrections
/// are local overlays, never destructive edits to the imported evidence.
public struct Portfolio: Codable, Sendable {
    public private(set) var accounts: [Account]
    public var isDemo: Bool { accounts.first?.book.isDemo == true }
    public var units: [String] { Set(accounts.map(\.book.currency)).sorted() }
    public var count: Int { accounts.reduce(0) { $0 + $1.book.rows.count } }
    public init(_ first: Book, binding: String? = nil) {
        accounts = [
            Account(id: UUID(), label: first.isDemo ? "Beispielkonto" : "Konto 1", binding: binding, book: first)
        ]
    }
    public func limited(to members: Set<UUID>?) -> Portfolio {
        var copy = self
        if let members { copy.accounts.removeAll { !members.contains($0.id) } }
        return copy
    }
    public mutating func forgetRules(_ id: UUID) throws {
        let i = try index(id)
        accounts[i].rules.removeAll()
    }
    private func index(_ id: UUID) throws -> Int {
        guard let i = accounts.firstIndex(where: { $0.id == id }) else { throw PortfolioIssue.unknown }
        return i
    }
    private func checkedLabel(_ value: String, except: UUID? = nil) throws -> String {
        let label = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = Cluster.normalized(label)
        guard !key.isEmpty, label.count <= 48, label.utf8.count <= 192,
            !label.unicodeScalars.contains(where: {
                CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl
            }),
            !accounts.contains(where: { $0.id != except && Cluster.normalized($0.label) == key })
        else { throw PortfolioIssue.label }
        return label
    }
    public mutating func rename(_ id: UUID, _ value: String) throws {
        let i = try index(id)
        accounts[i].label = try checkedLabel(value, except: id)
    }
    public mutating func move(_ id: UUID, by offset: Int) throws {
        let i = try index(id)
        guard (-1...1).contains(offset), accounts.indices.contains(i + offset) else { return }
        accounts.swapAt(i, i + offset)
    }

    @discardableResult
    public mutating func add(_ book: Book, name: String, binding: String? = nil) throws -> UUID {
        guard !isDemo, !book.isDemo else { throw PortfolioIssue.demo }
        guard accounts.count < 24, count + book.rows.count <= 12000 else { throw PortfolioIssue.limit }
        guard
            !accounts.contains(where: { account in
                if let binding, let other = account.binding {
                    if binding == other { return true }
                    if account.book.origin == book.origin { return false }
                }
                return account.overlaps(book)
            })
        else { throw PortfolioIssue.duplicate }
        let next = Account(id: UUID(), label: try checkedLabel(name), binding: binding, book: book)
        accounts.append(next)
        return next.id
    }
    public mutating func merge(_ incoming: Book, into id: UUID, binding: String? = nil) throws {
        let i = try index(id)
        guard !isDemo, !incoming.isDemo else { throw PortfolioIssue.demo }
        guard accounts[i].binding == binding else { throw PortfolioIssue.source }
        if accounts.contains(where: {
            $0.id != id && (binding == nil || $0.book.origin != incoming.origin) && $0.overlaps(incoming)
        }) {
            throw PortfolioIssue.duplicate
        }
        let next = try accounts[i].combined(with: incoming)
        guard count - accounts[i].book.rows.count + next.rows.count <= 12000 else { throw PortfolioIssue.limit }
        accounts[i].book = next
    }
    public func selected(_ currency: String, account: UUID? = nil) -> [Account] {
        accounts.filter { $0.book.currency == currency && (account == nil || $0.id == account) }
    }
    public func book(_ currency: String, account: UUID? = nil) throws -> Book {
        let sources = selected(currency, account: account)
        guard let first = sources.first, let end = sources.map(\.book.lastMonth).max() else {
            throw PortfolioIssue.unknown
        }
        var combined = Book(
            origin: first.book.origin, currency: currency, rows: sources.flatMap(\.resolved),
            duplicates: sources.reduce(0) { $0 + $1.book.duplicates }, lastMonth: end)
        combined.accountCount = sources.count
        let observed = Dictionary(
            grouping: combined.rows.filter { $0.kind != .pending && $0.kind != .review }, by: \.month)
        let presence = combined.months.map { month in
            Set((observed[month] ?? []).map { $0.id.prefix(36) }).count
        }
        combined.observedAccounts = presence
        combined.missingAccountMonths = sources.count * 6 - presence.reduce(0, +)
        return combined
    }
    public mutating func assign(
        _ key: String, to category: Cluster, currency: String, account: UUID? = nil, members: Set<UUID>? = nil
    ) {
        guard !key.isEmpty else { return }
        for i in accounts.indices
        where accounts[i].book.currency == currency && (account == nil || accounts[i].id == account) {
            guard members?.contains(accounts[i].id) != false,
                accounts[i].book.rows.contains(where: { $0.expense != 0 && $0.normalized == key })
            else { continue }
            accounts[i].groups[key] = category
        }
    }
    public mutating func resolve(_ token: String, as kind: Movement, category: Cluster, remember: Bool = false) throws
    {
        let pieces = token.split(separator: ":", maxSplits: 1)
        guard pieces.count == 2, let uuid = UUID(uuidString: String(pieces[0])) else { throw PortfolioIssue.unknown }
        let index = try index(uuid)
        guard let row = accounts[index].book.rows.first(where: { $0.id == pieces[1] }),
            row.resolvable, row.kind != .pending, row.amount != 0,
            kind == .purchase && row.amount < 0 || [.refund, .income].contains(kind) && row.amount > 0
                || kind == .transfer
        else { throw PortfolioIssue.locked }
        let choice = Account.Decision(movement: kind, category: category)
        if remember {
            guard let name = accounts[index].match(row), kind != .transfer else { throw PortfolioIssue.locked }
            accounts[index].rules[name] = choice
        }
        accounts[index].decisions[row.id] = choice
    }
}

extension Account {
    var validForTransfer: Bool {
        guard !label.isEmpty, label.count <= 48, label.utf8.count <= 192,
              !label.unicodeScalars.contains(where: { $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) }),
              (binding?.utf8.count ?? 0) <= 256, groups.count <= 12_000, decisions.count <= 12_000, rules.count <= 12_000
        else { return false }
        return true
    }
}
extension Portfolio {
    mutating func appendManual(_ row: Entry, to userAccount: UUID) throws {
        let idx = try index(userAccount)
        guard !isDemo, count < 12_000, accounts[idx].book.origin == .workspace,
              row.id.hasPrefix("m-") else { throw CumulusIssue.invalid }
        let prior = accounts[idx].book
        let next = max(prior.lastMonth, min(row.month, Book.previousMonth))
        accounts[idx].book = Book(origin: .workspace, currency: prior.currency, rows: prior.rows + [row],
                                  duplicates: prior.duplicates, lastMonth: next)
    }
    mutating func removeManual(_ resolvedID: String) throws {
        let parts = resolvedID.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let id = UUID(uuidString: String(parts[0])), parts[1].hasPrefix("m-") else {
            throw CumulusIssue.invalid
        }
        let i = try index(id), key = String(parts[1])
        guard accounts[i].book.origin == .workspace, let row = accounts[i].book.rows.firstIndex(where: { $0.id == key })
        else { throw CumulusIssue.invalid }
        accounts[i].book.rows.remove(at: row)
        accounts[i].decisions[key] = nil
    }
}
