import Foundation

/// A counterfactual over the observed slice only. Reduce the lower endpoint
/// by every unmatched refund, since it could have covered the chosen tickets.
/// The upper endpoint can never exceed the remaining net cost.
enum ObservedEffect {
    static func interval(paid: [Int], net: Int, replacing n: Int) -> ClosedRange<Int>? {
        guard n >= 2, n <= paid.count / 2, net > 0, paid.allSatisfy({ $0 > 0 }) else { return nil }
        let gross = paid.reduce(0, +)
        guard net <= gross else { return nil }
        let low = max(0, paid.prefix(n).reduce(0, +) - (gross - net))
        let high = min(net, paid.suffix(n).reduce(0, +))
        return low...high
    }
}

extension Handoff {
    public struct Experiment: Equatable, Sendable, Identifiable {
        public var id: String { unit + ":" + name }
        public let unit: String
        public let name: String
        public let from: String
        public let until: String
        public let purchases: Int
        public let gross: Int
        public let net: Int
        let limits: [ClosedRange<Int>]
        public var maximum: Int { limits.count + 1 }
        public func effect(replacing n: Int, costEach: Int) -> ClosedRange<Int>? {
            guard (2...maximum).contains(n), Habit.costRange.contains(costEach) else { return nil }
            let chosen = limits[n - 2]
            let extra = n * costEach
            return (chosen.lowerBound - extra)...(chosen.upperBound - extra)
        }
    }

    struct ExperimentData {
        let unit: String, name: String
        var months = Set<String>(), net = 0
        var amounts = [Int]()
        mutating func record(_ amount: Int, on day: String) {
            net -= amount
            months.insert(String(day.prefix(7)))
            if amount < 0 { amounts.append(-amount) }
        }
        func finish() -> Experiment? {
            guard amounts.count >= 4, net > 0, let from = months.min(), let until = months.max() else { return nil }
            let paid = amounts.sorted()
            let limits = (2...min(12, paid.count / 2)).compactMap {
                ObservedEffect.interval(paid: paid, net: net, replacing: $0)
            }
            guard !limits.isEmpty else { return nil }
            return Experiment(
                unit: unit, name: name, from: from, until: until, purchases: paid.count,
                gross: paid.reduce(0, +), net: net, limits: limits)
        }
    }
}
