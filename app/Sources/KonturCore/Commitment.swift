import Foundation

/// A decision taken before the target month. No future refit of the caps or baseline.
public struct Commitment: Codable, Identifiable, Sendable {
    public struct Limit: Codable, Identifiable, Equatable, Sendable {
        public let category: Cluster
        public let baseline: Int
        public let cap: Int
        public var id: Cluster { category }
    }
    public let id: UUID
    public let members: Set<UUID>
    public let currency: String
    public let month: String
    public let through: String
    public let goal: Goal
    public let limits: [Limit]
    public let demo: Bool
    private var confirmed: String?
    public init(
        _ portfolio: Portfolio, currency: String, account: UUID? = nil, goal: Goal,
        lastClosed: String = Book.previousMonth
    ) throws {
        let book = try portfolio.book(currency, account: account)
        let plan = Rollup(book).plan(goal)
        guard plan.observed, !plan.steps.isEmpty, lastClosed == Book.shift(lastClosed, 0), !lastClosed.isEmpty,
            book.lastMonth <= lastClosed || book.isDemo
        else { throw PortfolioIssue.history }
        id = UUID()
        members = Set(portfolio.selected(currency, account: account).map(\.id))
        self.currency = currency
        through = book.lastMonth
        demo = book.isDemo
        month = Book.shift(book.isDemo ? book.lastMonth : lastClosed, book.isDemo ? 1 : 2)
        self.goal = goal
        limits = plan.steps.map { Limit(category: $0.category, baseline: $0.baseline, cap: $0.cap) }
    }

    public func matches(_ portfolio: Portfolio, currency: String, account: UUID?) -> Bool {
        currency == self.currency && members == Set(portfolio.selected(currency, account: account).map(\.id))
    }

    private func facts(_ p: Portfolio) throws -> (rows: [Entry], missing: Int, fingerprint: String) {
        let selected = p.accounts.filter { members.contains($0.id) && $0.book.currency == currency }
        guard p.isDemo == demo, selected.count == members.count else { throw PortfolioIssue.unknown }
        var missing = 0
        var rows = [Entry]()
        for source in selected {
            let slice = source.resolved.filter { $0.month == month }
            if !slice.contains(where: { ![.review, .pending].contains($0.kind) }) { missing += 1 }
            rows += slice
        }
        let parts = rows.map {
            Importer.digest([$0.id, $0.kind.rawValue, $0.date, String($0.amount), $0.category.rawValue])
        }.sorted()
        return (rows, missing, Importer.digest(parts))
    }
    // Independent fictional follow-up for native and offline previews.
    public static let fictionalMonth: [Cluster: Int] = [
        .dining: 13900, .takeaway: 11840, .coffee: 8210, .taxi: 6710, .shopping: 17940, .sport: 4790, .travel: 0,
    ]
    public func progress(_ p: Portfolio, lastClosed: String = Book.previousMonth, preview: Bool = false) throws
        -> FollowUp
    {
        let facts = try facts(p)
        let blocked = facts.rows.filter {
            $0.kind == .pending || $0.kind == .review || ($0.expense != 0 && $0.category == .other)
        }.count
        let state: FollowUp.State
        if demo && preview {
            state = .example
        } else if facts.rows.isEmpty {
            state = .waiting
        } else if month > lastClosed {
            state = .tracking
        } else if facts.missing > 0 || blocked > 0 {
            state = .partial
        } else if confirmed == facts.fingerprint {
            state = .checked
        } else {
            state = confirmed == nil ? .confirm : .changed
        }
        let lines = limits.map { limit in
            let net = facts.rows.filter { $0.category == limit.category }.reduce(0) { $0 + $1.expense }
            return FollowUp.Line(
                limit: limit, spent: state == .example ? Self.fictionalMonth[limit.category, default: 0] : net)
        }
        return FollowUp(
            month: month, through: through, goal: goal, state: state, lines: lines,
            missing: state == .example ? 0 : facts.missing, unresolved: blocked)
    }
    public mutating func confirm(_ p: Portfolio, lastClosed: String = Book.previousMonth) throws {
        let stage = try progress(p, lastClosed: lastClosed).state
        guard !demo, stage == .confirm || stage == .changed else { throw PortfolioIssue.incomplete }
        confirmed = try facts(p).fingerprint
    }
}

/// Strictly aggregate. No account identifiers, merchant names or day-level events.
public struct FollowUp: Sendable {
    public enum State: String, Sendable { case waiting, tracking, partial, confirm, checked, changed, example }
    public struct Line: Identifiable, Sendable {
        public let limit: Commitment.Limit
        public let spent: Int
        public var id: Cluster { limit.category }
        public var remaining: Int { limit.cap - spent }
        public var change: Int { limit.baseline - spent }
    }
    public let month: String
    public let through: String
    public let goal: Goal
    public let state: State
    public let lines: [Line]
    public let missing: Int
    public let unresolved: Int
    public var planned: Int { lines.reduce(0) { $0 + $1.limit.baseline - $1.limit.cap } }
    public var difference: Int? {
        guard state == .checked || state == .example else { return nil }
        return lines.reduce(0) { $0 + $1.change }
    }
}

public struct Notebook: Codable, Sendable {
    public var portfolio: Portfolio
    public private(set) var currency: String
    public private(set) var account: UUID?
    public private(set) var members: Set<UUID>?
    public var scoped: Portfolio { portfolio.limited(to: members) }
    private var goals = [String: Goal]()
    private var scenarios = [String: Routine]()
    // Absent in pre-dashboard notebooks. Each board follows the exact set
    // of accounts and currency to which it was written.
    var boardArchive: [AgentBoard]?
    private var selectionKey: String {
        currency + ":"
            + scoped.selected(currency, account: account).map { $0.id.uuidString }.sorted().joined(separator: "|")
    }
    public var scenario: Routine? {
        get { scenarios[selectionKey] }
        set {
            if newValue?.valid != false { scenarios[selectionKey] = newValue }
        }
    }
    public private(set) var commitments = [Commitment]()
    public init(_ first: Book, binding: String? = nil) {
        self.portfolio = Portfolio(first, binding: binding)
        self.currency = first.currency
    }
    public mutating func select(_ currency: String, account: UUID? = nil) throws {
        guard !portfolio.selected(currency, account: account).isEmpty else { throw PortfolioIssue.unknown }
        self.account = account
        self.members = nil
        self.currency = currency
    }
    public mutating func select(_ decision: Commitment) throws {
        guard let saved = commitments.first(where: { $0.id == decision.id }),
            saved.members.isSubset(of: Set(portfolio.accounts.map(\.id)))
        else { throw PortfolioIssue.unknown }
        self.currency = saved.currency
        self.account = saved.members.count == 1 ? saved.members.first : nil
        self.members = saved.members
    }
    public var book: Book { get throws { try scoped.book(currency, account: account) } }
    public var goal: Goal {
        get { goals[currency] ?? Goal() }
        set { if Goal.allowed.contains(newValue.target) { goals[currency] = newValue } }
    }
    public var matching: [Commitment] {
        commitments.filter { $0.matches(scoped, currency: currency, account: account) }.sorted { $0.month > $1.month }
    }
    public mutating func pin(lastClosed: String = Book.previousMonth) throws {
        let item = try Commitment(scoped, currency: currency, account: account, goal: goal, lastClosed: lastClosed)
        guard !matching.contains(where: { $0.month == item.month }) else { throw PortfolioIssue.pinned }
        commitments.append(item)
    }
    public mutating func confirm(_ id: UUID, lastClosed: String = Book.previousMonth) throws {
        guard let i = commitments.firstIndex(where: { $0.id == id }),
            commitments[i].matches(scoped, currency: currency, account: account)
        else { throw PortfolioIssue.unknown }
        try commitments[i].confirm(portfolio, lastClosed: lastClosed)
    }
    public mutating func cancel(_ id: UUID, lastClosed: String = Book.previousMonth) throws {
        guard let item = matching.first(where: { $0.id == id }), item.demo || item.month > Book.shift(lastClosed, 1)
        else { throw PortfolioIssue.locked }
        commitments.removeAll { $0.id == id }
    }
}

extension Notebook {
    var validForTransfer: Bool {
        let ids = Set(portfolio.accounts.map(\.id))
        guard validBoards, goals.values.allSatisfy({ Goal.allowed.contains($0.target) }),
              scenarios.values.allSatisfy({ $0.valid }), commitments.count <= 2_000,
              Set(commitments.map(\.id)).count == commitments.count else { return false }
        return commitments.allSatisfy { c in
            !c.members.isEmpty && c.members.isSubset(of: ids) && Importer.currencies.contains(c.currency) &&
            c.month.count == 7 && c.month == Book.shift(c.month,0) &&
            c.through.count == 7 && c.through == Book.shift(c.through,0) &&
            Goal.allowed.contains(c.goal.target) && c.limits.count <= Cluster.allCases.count &&
            Set(c.limits.map(\.category)).count == c.limits.count &&
            c.limits.allSatisfy { $0.cap >= 0 && $0.cap <= $0.baseline && $0.baseline <= 1_200_000_000_000_000 }
        }
    }
}
