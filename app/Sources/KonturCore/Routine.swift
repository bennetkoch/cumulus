import Foundation

/// How many purchases of one kind a person is willing to replace in a month.
/// Each category may be specified once, so an expense can only be avoided once.
public struct Substitute: Identifiable, Sendable, Equatable, Codable {
    public let category: Cluster
    public var maximum: Int
    public var cost: Int
    public var id: String { category.id }
    public init(_ category: Cluster, maximum: Int, cost: Int) {
        self.category = category
        self.maximum = maximum
        self.cost = cost
    }
    public var valid: Bool {
        Habit.types.contains(category) && (1...12).contains(maximum) && Habit.costRange.contains(cost)
    }
}

public struct Routine: Sendable, Equatable, Codable {
    public var options: [Substitute]
    public var maximum: Int
    public init(options: [Substitute], maximum: Int) {
        self.options = options
        self.maximum = maximum
    }
    public var valid: Bool {
        (1...24).contains(maximum) && (1...Habit.types.count).contains(options.count) && options.allSatisfy(\.valid)
            && Set(options.map(\.category)).count == options.count
    }
    public static let example = Routine(
        options: [
            Substitute(.takeaway, maximum: 6, cost: 600), Substitute(.taxi, maximum: 3, cost: 300),
            Substitute(.dining, maximum: 3, cost: 800), Substitute(.coffee, maximum: 4, cost: 120),
        ], maximum: 10)
}

public struct RoutineResult: Sendable, Equatable {
    public struct Change: Identifiable, Sendable, Equatable {
        public let substitute: Substitute
        public let count: Int
        public let months: [Trial.Month]
        public var id: String { substitute.id }
        public var average: Int { months.reduce(0) { $0 + $1.effect } / 3 }
    }
    public struct Point: Identifiable, Sendable, Equatable {
        public let count: Int
        public let minimum: Int
        public var id: Int { count }
    }
    public let changes: [Change]
    public let trainingMinimum: Int
    public let frontier: [Point]
    public let target: Int
    public var count: Int { changes.reduce(0) { $0 + $1.count } }
    public var net: [Int] { (0..<3).map { i in changes.reduce(0) { $0 + $1.months[i].effect } } }
    public var average: Int { net.reduce(0, +) / 3 }
    public var weakest: Int { net.min() ?? 0 }
    public var hits: Int { net.filter { $0 >= target }.count }
    public var covered: Bool { trainingMinimum >= target }
}

extension Rollup {
    /// Exact search over a bounded number of combinations. The first three months
    /// determine the choices. Later months only score the selected intervention.
    public func optimize(_ routine: Routine, goal: Goal) -> RoutineResult? {
        guard canCompare, routine.valid, Goal.allowed.contains(goal.target),
            goal.protect.isDisjoint(with: routine.options.map(\.category))
        else { return nil }
        func effect(_ b: Bucket, _ i: Int, _ count: Int, _ cost: Int) -> Trial.Month {
            let n = b.purchases[i]
            let removed = min(n, count)
            guard removed > 0 else { return .init(purchases: n, omitted: 0, avoided: 0, extra: 0) }
            let gross = b.gross[i]
            let avoided = gross / n * removed + (gross % n) * removed / n
            return .init(
                purchases: n, omitted: removed, avoided: min(max(0, b.net[i]), avoided), extra: cost * removed)
        }
        struct Candidate {
            let input: Substitute
            let bucket: Bucket
            let k: Int
            let x: Int
            let y: Int
            let z: Int
        }
        let choices: [[Candidate]] = routine.options.sorted { $0.id < $1.id }.compactMap { option in
            guard let b = categories.first(where: { $0.category == option.category }), b.canPlan else { return nil }
            let maximum = min(option.maximum, b.purchases.prefix(3).min() ?? 0)
            guard maximum > 0 else { return nil }
            return (1...maximum).map { n in
                Candidate(
                    input: option, bucket: b, k: n, x: effect(b, 0, n, option.cost).effect,
                    y: effect(b, 1, n, option.cost).effect, z: effect(b, 2, n, option.cost).effect)
            }
        }
        guard !choices.isEmpty else { return nil }
        var selected = [Candidate]()
        var best = [Candidate]()
        var maximumByCount = [Int](repeating: 0, count: routine.maximum + 1)
        var score = (goal.target, 0, 0, 0)
        var minimum = 0
        func search(_ i: Int, _ k: Int, _ a: Int, _ b: Int, _ c: Int) {
            if i == choices.count || k == routine.maximum {
                let floor = min(a, b, c)
                maximumByCount[k] = max(maximumByCount[k], floor)
                // Shortfall first. Among solutions with equal shortfall prefer
                // fewer swaps, then fewer affected routines, then a wider margin.
                let value = (max(0, goal.target - floor), k, selected.count, -floor)
                if value < score {
                    score = value
                    minimum = floor
                    best = selected
                }
                return
            }
            search(i + 1, k, a, b, c)
            for item in choices[i] where k + item.k <= routine.maximum {
                selected.append(item)
                search(i + 1, k + item.k, a + item.x, b + item.y, c + item.z)
                selected.removeLast()
            }
        }
        search(0, 0, 0, 0, 0)
        var frontier = [RoutineResult.Point]()
        for (count, value) in maximumByCount.enumerated() where value > (frontier.last?.minimum ?? 0) {
            frontier.append(.init(count: count, minimum: value))
        }
        let changes = best.map { picked in
            RoutineResult.Change(
                substitute: picked.input, count: picked.k,
                months: (3..<6).map { effect(picked.bucket, $0, picked.k, picked.input.cost) })
        }
        return RoutineResult(changes: changes, trainingMinimum: minimum, frontier: frontier, target: goal.target)
    }
}
