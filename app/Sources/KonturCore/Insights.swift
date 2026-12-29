import Foundation

public struct Bucket: Codable, Sendable, Equatable, Identifiable {
    public let category: Cluster
    public let net: [Int]
    public let purchases: [Int]
    public let gross: [Int]
    public var id: String { category.id }
    public var total: Int { net.reduce(0, +) }
    public var recent: Int { net.suffix(3).reduce(0, +) / 3 }
    public var earlier: Int { net.prefix(3).reduce(0, +) / 3 }
    public var change: Int { recent - earlier }
    public var drivers: Drivers? {
        let first = purchases.prefix(3).reduce(0, +)
        let last = purchases.suffix(3).reduce(0, +)
        guard first > 0, last > 0 else { return nil }
        let p = gross.prefix(3).reduce(0, +)
        let q = gross.suffix(3).reduce(0, +)
        let earlyAverage = p / first
        let lateAverage = q / last
        // Decompose the three-month change at the old mean ticket size, with a cent-exact residual.
        let frequency = (last - first) * earlyAverage
        let mixed = q - p - frequency
        let refunds = (net.suffix(3).reduce(0, +) - net.prefix(3).reduce(0, +)) - (q - p)
        return Drivers(
            countBefore: first, countAfter: last, basketBefore: earlyAverage, basketAfter: lateAverage,
            visits: frequency, ticket: mixed, refunds: refunds)
    }
    public var typical: Int { net.prefix(3).sorted()[1] }
    public var canPlan: Bool {
        let fixedLike = purchases.prefix(3).allSatisfy { $0 == 1 } && Set(gross.prefix(3)).count == 1
        return category.adjustable && !fixedLike && net.prefix(3).allSatisfy { $0 > 0 } && typical >= 1000
    }
}

public struct Drivers: Sendable, Equatable {
    public let countBefore: Int, countAfter: Int, basketBefore: Int, basketAfter: Int
    public let visits: Int, ticket: Int, refunds: Int
}

public struct RepeatCharge: Sendable, Identifiable {
    public let merchant: String
    public let category: Cluster
    public let history: [Int]
    public let id: String
    public var current: Int { history.last ?? 0 }
    public var beforeChange: Int? {
        if history.count >= 3 {
            for i in stride(from: history.count - 2, through: 1, by: -1) {
                if history[i] != current && history[i] == history[i - 1] { return history[i] }
                if history[i] != current { return nil }
            }
        }
        return nil
    }
    public var difference: Int { beforeChange.map { current - $0 } ?? 0 }
}

/// Contains no source references, names, raw dates or user-entered text.
public struct Rollup: Codable, Sendable, Equatable {
    public struct RepeatSummary: Codable, Sendable, Equatable {
        public let category: Cluster
        public let current: Int
        public let change: Int
        public let months: Int
    }
    public let demo: Bool
    public let months: [String]
    public let currency: String
    public let categories: [Bucket]
    public let repeats: [RepeatSummary]
    public let counts: [Int]
    public let quickChecks: [QuickCheck]
    public let unclassified: Int
    public let pending: Int
    public let review: Int
    public let duplicates: Int
    public let outside: Int
    public var totals: [Int] { months.indices.map { i in categories.reduce(0) { $0 + $1.net[i] } } }
    public var observedMonths: Int { counts.filter { $0 > 0 }.count }
    public let accountCount: Int
    public let missingAccountMonths: Int
    public let observedAccounts: [Int]
    public var canCompare: Bool {
        observedMonths == 6 && missingAccountMonths == 0 && (demo || (months.last ?? "") <= Book.previousMonth)
    }
    public var repeatCost: Int { repeats.reduce(0) { $0 + $1.current } }

    public init(_ book: Book, repeats known: [RepeatCharge]? = nil) {
        accountCount = book.accountCount
        let observed = Set(book.rows.filter { $0.kind != .pending && $0.kind != .review }.map(\.month))
        let presence = book.observedAccounts ?? book.months.map { observed.contains($0) ? 1 : 0 }
        observedAccounts = presence
        missingAccountMonths = book.accountCount * 6 - presence.reduce(0, +)
        demo = book.isDemo
        currency = book.currency
        let window = book.months
        months = window
        let spending = book.expenses
        let groups = Dictionary(grouping: spending, by: \.category)
        let buckets = groups.map { group, rows in
            let numbers = Dictionary(grouping: rows.filter { $0.kind == .purchase }, by: \.month)
            return Bucket(
                category: group, net: book.series(rows), purchases: window.map { numbers[$0]?.count ?? 0 },
                gross: book.series(rows.filter { $0.kind == .purchase }))
        }
        categories = buckets.sorted { $0.total == $1.total ? $0.id < $1.id : $0.total > $1.total }
        counts = window.indices.map { i in buckets.reduce(0) { $0 + $1.purchases[i] } }
        repeats = (known ?? book.recurring()).map {
            RepeatSummary(category: $0.category, current: $0.current, change: $0.difference, months: $0.history.count)
        }
        quickChecks = QuickCheck.make(book)
        unclassified = groups[.other]?.count ?? 0
        pending = book.pending
        review = book.review
        duplicates = book.duplicates
        outside = book.otherMonths
    }
}

extension Book {
    /// A hint, not a contract. Require one similar debit per month ending in the most recent month.
    public func recurring() -> [RepeatCharge] {
        let permitted: Set<Cluster> = [.home, .bills, .digital, .transit, .sport]
        let byMerchant = Dictionary(grouping: expenses, by: \.normalized)
        let window = months.reversed()
        return byMerchant.compactMap { key, entries -> RepeatCharge? in
            guard !key.isEmpty, let item = entries.first, permitted.contains(item.category),
                entries.allSatisfy({ $0.category == item.category && $0.kind == .purchase })
            else { return nil }
            let byMonth = Dictionary(grouping: entries, by: \.month)
            var history = [Int]()
            var days = [Int]()
            for month in window {
                guard let group = byMonth[month], group.count == 1, let row = group.first,
                    let day = Int(row.date.suffix(2))
                else { break }
                history.append(row.expense)
                days.append(day)
            }
            guard history.count >= 3, let upper = days.max(), let lower = days.min(), upper - lower <= 5,
                let low = history.min(), let high = history.max(), high * 100 <= low * 150,
                Set(history).count <= 2
            else { return nil }
            return RepeatCharge(
                merchant: item.merchant, category: item.category, history: Array(history.reversed()), id: key)
        }.sorted { a, b in
            if abs(a.difference) != abs(b.difference) { return abs(a.difference) > abs(b.difference) }
            return a.current == b.current ? a.id < b.id : a.current > b.current
        }
    }
}
