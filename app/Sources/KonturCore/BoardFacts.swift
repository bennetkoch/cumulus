import Foundation

extension Book {
    /// Historical tools work from six closed calendar months. An active
    /// dashboard must include more recent entries without quietly extending
    /// a historical MCP grant. Only an observed month can move the window.
    public func reportingWindow(closedThrough: String = Book.previousMonth) -> Self {
        guard !isDemo else { return self }
        let current = Self.shift(closedThrough, 1)
        guard !current.isEmpty, lastMonth < current,
              let latest = rows.lazy.map(\.month).filter({ $0 > lastMonth && $0 <= current }).max()
        else { return self }
        var view = Self(origin: origin, currency: currency, rows: rows, duplicates: duplicates, lastMonth: latest)
        view.accountCount = accountCount
        if let observedAccounts {
            let previous = Dictionary(zip(months, observedAccounts), uniquingKeysWith: min)
            let grouped = Dictionary(grouping: rows, by: \.month)
            let next = view.months.map { month -> Int in
                if let value = previous[month] { return value }
                let posted = (grouped[month] ?? []).filter {
                    $0.kind != .pending && $0.kind != .review && $0.kind != .transfer
                }
                if accountCount == 1 { return posted.isEmpty ? 0 : 1 }
                let ids = Set(posted.compactMap { row -> UUID? in
                    guard row.id.dropFirst(36).first == ":" else { return nil }
                    return UUID(uuidString: String(row.id.prefix(36)))
                })
                return min(accountCount, ids.count)
            }
            view.observedAccounts = next
            view.missingAccountMonths = accountCount * 6 - next.reduce(0, +)
        }
        return view
    }
}

/// Only aggregates cross the boundary to an agent. The same value model drives
/// the Mac, iPhone and MCP. A missing month is never treated as zero spending.
public struct BoardFacts: Sendable, Equatable {
    public struct Row: Sendable, Equatable {
        public let month: String
        public let observed: Int
        public let excluded: Int
        public let closed: Bool
        public let income: Int
        public let spending: Int
        public let categories: [Cluster: Int]
        public var margin: Int { income - spending }
        public func value(_ measure: BoardDraft.Measure, category: Cluster? = nil) -> Int {
            switch measure {
            case .income: return income
            case .spending: return category.map { categories[$0] ?? 0 } ?? spending
            case .margin: return margin
            }
        }
        public var breakdown: [(category: Cluster, amount: Int)] {
            categories.map { ($0.key, $0.value) }.sorted {
                $0.amount == $1.amount ? $0.category.id < $1.category.id : $0.amount > $1.amount
            }
        }
    }

    public enum Status: String, Sendable {
        case missing, pending, partial, beforeStart = "before_start", met, missed, observed
    }

    public struct Point: Sendable, Equatable {
        public let month: String
        public let actual: Int?
        public let status: Status
        /// Positive is favorable for both a spending ceiling and savings floor.
        public let difference: Int?
    }

    public let sample: Bool
    public let currency: String
    public let accounts: Int
    public let months: [Row]

    public init(_ original: Book, closedThrough: String = Book.previousMonth) {
        let book = original.reportingWindow(closedThrough: closedThrough)
        sample = book.isDemo
        currency = book.currency
        accounts = book.accountCount
        let rows = Dictionary(grouping: book.rows, by: \.month)
        let presence = book.observedAccounts
        months = book.months.enumerated().map { index, month in
            let entries = rows[month] ?? []
            var income = 0, spending = 0, excluded = 0, eligible = false
            var buckets = [Cluster: Int]()
            var sources = Set<Substring>()
            for item in entries {
                switch item.kind {
                case .income: income += item.amount
                case .purchase, .refund:
                    spending += item.expense
                    buckets[item.category, default: 0] += item.expense
                case .pending, .review: excluded += 1
                case .transfer: continue
                }
                if item.kind != .pending && item.kind != .review {
                    eligible = true
                    if book.accountCount > 1 {
                        // Only posted amounts qualify. An account with nothing
                        // but a transfer or a pending entry is still missing.
                        let prefix = item.id.prefix(36)
                        if item.id.dropFirst(36).first == ":", UUID(uuidString: String(prefix)) != nil {
                            sources.insert(prefix)
                        }
                    }
                }
            }
            // Portfolio.book computes presence for every selected account
            // separately. An isolated Book only represents a single account.
            let count = presence.flatMap { $0.indices.contains(index) ? $0[index] : nil }
                ?? (eligible ? 1 : 0)
            let coverage = book.accountCount == 1 ? count : min(count, max(1, sources.count))
            return Row(month: month, observed: eligible ? coverage : 0, excluded: excluded,
                       closed: book.isDemo || month <= closedThrough, income: income,
                       spending: spending, categories: buckets)
        }
    }

    public func evaluate(_ block: BoardDraft.Block) -> [Point] {
        months.map { row in
            let value = row.observed > 0 ? row.value(block.series, category: block.category) : nil
            func point(_ status: Status, _ difference: Int? = nil) -> Point {
                Point(month: row.month, actual: value, status: status, difference: difference)
            }
            if let start = block.start, row.month < start { return point(.beforeStart) }
            guard let value else { return point(.missing) }
            guard row.observed == accounts else { return point(.partial) }
            guard row.closed && row.excluded == 0 else { return point(.pending) }
            guard block.tracksGoal, let target = block.amount else { return point(.observed) }
            let delta = block.kind == .budget ? target - value : value - target
            return point(delta >= 0 ? .met : .missed, delta)
        }
    }

    /// The caller must separately grant access to incoming and outgoing totals.
    /// No row identifiers, profile names, bank text or account labels here.
    var summary: Payload {
        let series: [Payload] = months.map { row in
            var item: Payload = [
                "month": row.month, "observed_accounts": row.observed, "closed": row.closed,
                "pending_or_review_excluded": row.excluded,
            ]
            if row.observed != 0 {
                item["income_minor"] = row.income
                item["spending_minor"] = row.spending
                item["margin_minor"] = row.margin
                item["spending_by_category_minor"] = Dictionary(
                    uniqueKeysWithValues: row.categories.map { ($0.key.id, $0.value) })
            }
            return item
        }
        return [
            "source": sample ? "fictional_demo" : "owner_approved",
            "currency": currency, "scale": 100, "accounts": accounts, "months": series,
            "coverage": "Selected records only. Completeness is not verified. Missing amounts are unknown.",
            "method": "Margin is income less purchases after refunds. Excludes transfers, pending and review rows. Never a bank balance.",
        ]
    }
}

extension BoardDraft {
    /// Fictional example only. Real workspaces always start without a board.
    public static func example(english: Bool, ending: String) -> Self {
        func t(_ en: String, _ de: String) -> String { english ? en : de }
        return BoardDraft(
            id: "evenings", title: t("More dinners at home", "Öfter zu Hause essen"), currency: "EUR",
            blocks: [
                Block(.note, text: t(
                    "Try a monthly limit for deliveries. Keep sports and travel as they are. Check the total left after spending, including groceries.",
                    "Probiere ein Monatslimit für Lieferdienste aus. Sport und Reisen bleiben wie bisher. Prüfe, wie viel nach allen Ausgaben einschließlich Lebensmitteln übrig bleibt.")),
                Block(.budget, category: .takeaway, amount: 15000, start: Book.shift(ending, -2)),
                Block(.trend, measure: .spending, category: .takeaway),
                Block(.action, text: t(
                    "Pick two evenings for cooking. Ask me next month whether groceries absorbed the difference.",
                    "Plane zwei Kochabende ein. Frag mich nächsten Monat, wie viel davon für Lebensmittel draufging.")),
                Block(.savings, amount: 75000, start: Book.shift(ending, -2)),
                Block(.breakdown),
            ])
    }
}
