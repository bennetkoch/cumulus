import Foundation

/// A fixed, inspectable sensitivity range within an observed slice. No projection,
/// guessed missing months or disclosure of an arbitrary individual ticket.
public struct QuickCheck: Codable, Sendable, Equatable, Identifiable {
    public let category: Cluster
    public var id: Cluster { category }
    public let firstMonth: String
    public let lastMonth: String
    public let purchases: Int
    public let count: Int
    public let lower: Int
    public let upper: Int
    static func make(_ book: Book) -> [QuickCheck] {
        let expenses = book.expenses
        let candidates: [QuickCheck] = Habit.types.compactMap { cat in
            let groups = expenses.filter { $0.category == cat }
            let paid = groups.filter { $0.kind == .purchase }.map(\.expense).sorted()
            guard paid.count >= 4, let first = groups.map(\.month).min(), let last = groups.map(\.month).max() else {
                return nil
            }
            // Replace roughly one in four purchases. Never quote an individual transaction.
            let count = max(2, paid.count / 4)
            let net = groups.reduce(0) { $0 + $1.expense }
            guard let range = ObservedEffect.interval(paid: paid, net: net, replacing: count) else { return nil }
            return QuickCheck(
                category: cat, firstMonth: first, lastMonth: last, purchases: paid.count, count: count,
                lower: range.lowerBound, upper: range.upperBound)
        }
        return candidates.sorted { $0.lower == $1.lower ? $0.category.id < $1.category.id : $0.lower > $1.lower }
    }
    public func effect(cost: Int) -> ClosedRange<Int>? {
        guard Habit.costRange.contains(cost) else { return nil }
        return (lower - count * cost)...(upper - count * cost)
    }
}
