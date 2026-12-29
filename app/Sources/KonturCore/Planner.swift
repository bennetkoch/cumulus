import Foundation

public enum Pace: String, CaseIterable, Codable, Sendable, Identifiable {
    case gentle, balanced, strong
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .gentle: "Sanft"
        case .balanced: "Ausgewogen"
        case .strong: "Intensiv"
        }
    }
    public var level: Int {
        switch self {
        case .gentle: 1
        case .balanced: 2
        case .strong: 3
        }
    }
    public var percent: Int { level * 15 }
}

public struct Goal: Codable, Equatable, Sendable {
    public static let allowed = 100...5_000_000
    /// A bare monetary input, never interpreted as a thousands-separated value.
    public static func cents(_ value: String) -> Int? {
        guard value.utf8.count <= 32 else { return nil }
        let clean = value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard clean.range(of: #"^[0-9]{1,5}(?:\.[0-9]{1,2})?\z"#, options: .regularExpression) != nil else {
            return nil
        }
        let parts = clean.split(separator: ".")
        guard let integer = Int(parts[0]) else { return nil }
        let amount = integer * 100 + (parts.count == 1 ? 0 : Int((String(parts[1]) + "00").prefix(2)) ?? 0)
        return allowed.contains(amount) ? amount : nil
    }
    public var inputValue: String {
        if target % 100 == 0 { return String(target / 100) }
        return String(target / 100) + "," + String(format: "%02d", target % 100)
    }
    public var target: Int
    public var pace: Pace
    public var protect: Set<Cluster>
    public init(target: Int = 15000, pace: Pace = .balanced, protect: Set<Cluster> = [.sport, .travel]) {
        self.target = target
        self.pace = pace
        self.protect = protect
    }
}

public struct Step: Equatable, Sendable, Identifiable {
    public let category: Cluster
    public let baseline: Int
    public let reduction: Int
    public let percent: Int
    public let replay: [Int]
    public var id: String { category.id }
    public var cap: Int { baseline - reduction }
}

public struct Plan: Equatable, Sendable {
    public let goal: Goal
    public let steps: [Step]
    public let observed: Bool
    public var planned: Int { steps.reduce(0) { $0 + $1.reduction } }
    public var gap: Int { max(0, goal.target - planned) }
    public var replay: [Int] { (0..<3).map { i in steps.reduce(0) { $0 + $1.replay[i] } } }
    public var average: Int { replay.reduce(0, +) / 3 }
    public var hits: Int { replay.filter { $0 >= goal.target }.count }
}

extension Rollup {
    /// Exhaustive, deterministic optimization on three training months.
    /// The trailing three months play no part in estimating or selecting the steps.
    public func plan(_ goal: Goal) -> Plan {
        guard canCompare, Goal.allowed.contains(goal.target) else {
            return Plan(goal: goal, steps: [], observed: false)
        }
        let inputs = categories.filter { $0.canPlan && !goal.protect.contains($0.category) }
            .sorted { $0.id < $1.id }
        // At most 7 adjustable categories × four choices each, including "leave unchanged".
        let choices = inputs.map { bucket in
            (1...goal.pace.level).compactMap { level -> (cost: Int, step: Step)? in
                let typical = bucket.typical
                let percent = level * 15
                let cut = (typical * percent / 10000) * 100
                guard cut > 0 else { return nil }
                let cap = typical - cut
                let replay = bucket.net.suffix(3).map { spend in
                    // Never count a month already below the cap. Never simulate
                    // a bigger percentage cut than the chosen intensity.
                    min(max(0, spend - cap), max(0, spend) * percent / 100)
                }
                return (
                    4 + level * level,
                    Step(
                        category: bucket.category, baseline: typical, reduction: cut, percent: percent, replay: replay
                    )
                )
            }
        }
        var best = [Step]()
        var chosen = [Step]()
        var score = (goal.target, 0, 0)
        func search(_ i: Int, _ sum: Int, _ difficulty: Int) {
            if i == choices.count || sum >= goal.target {
                let next = (max(0, goal.target - sum), difficulty, max(0, sum - goal.target))
                if next < score {
                    score = next
                    best = chosen
                }
                return
            }
            search(i + 1, sum, difficulty)
            for pair in choices[i] {
                chosen.append(pair.step)
                search(i + 1, sum + pair.step.reduction, difficulty + pair.cost)
                chosen.removeLast()
            }
        }
        search(0, 0, 0)
        best.sort { a, b in a.reduction == b.reduction ? a.id < b.id : a.reduction > b.reduction }
        return Plan(goal: goal, steps: best, observed: true)
    }
}
