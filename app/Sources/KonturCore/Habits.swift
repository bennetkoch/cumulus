import Foundation

/// An alternate, single-habit scenario. Never additive to the category-limit plan.
public struct Habit: Sendable, Equatable {
    public static let types: [Cluster] = [.takeaway, .dining, .coffee, .taxi, .shopping]
    public static let maximum = 12000
    public static let costRange = 0...1_000_000
    public let category: Cluster
    public let keep: Int
    public let replacement: Int
    public init(category: Cluster, keep: Int, replacement: Int) {
        self.category = category
        self.keep = keep
        self.replacement = replacement
    }
    public var valid: Bool {
        Self.types.contains(category) && (0...Self.maximum).contains(keep) && Self.costRange.contains(replacement)
    }
}
public struct Trial: Sendable, Equatable {
    public struct Month: Sendable, Equatable {
        public let purchases: Int
        public let omitted: Int
        public let avoided: Int
        public let extra: Int
        public var effect: Int { avoided - extra }
    }
    public let input: Habit
    public let months: [Month]
    public let maxKeepAtGoal: Int?
    public var average: Int { months.reduce(0) { $0 + $1.effect } / 3 }
    public var additional: Int { months.reduce(0) { $0 + $1.extra } / 3 }
    public var avoided: Int { months.reduce(0) { $0 + $1.avoided } / 3 }
}
extension Rollup {
    public func trial(_ input: Habit, for goal: Goal) -> Trial? {
        guard input.valid, Goal.allowed.contains(goal.target), !goal.protect.contains(input.category),
            canCompare, let b = categories.first(where: { $0.category == input.category }),
            b.purchases.suffix(3).contains(where: { $0 > 0 })
        else { return nil }
        func simulate(_ i: Int, _ cap: Int) -> Trial.Month {
            let n = b.purchases[i]
            let omitted = max(0, n - cap)
            guard omitted > 0 else { return .init(purchases: n, omitted: 0, avoided: 0, extra: 0) }
            let gross = b.gross[i]
            let avoided = gross / n * omitted + (gross % n) * omitted / n
            // A refund cannot be saved a second time. Substitutes may cost more.
            return .init(
                purchases: n, omitted: omitted, avoided: min(max(b.net[i], 0), avoided),
                extra: omitted * input.replacement)
        }
        let recent = 3..<6
        let upper = b.purchases.suffix(3).min() ?? 0
        let keep = stride(from: upper, through: 0, by: -1).first { cap in
            recent.allSatisfy { simulate($0, cap).effect >= goal.target }
        }
        return Trial(input: input, months: recent.map { simulate($0, input.keep) }, maxKeepAtGoal: keep)
    }
}
