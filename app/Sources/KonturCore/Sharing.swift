import CoreFoundation
import Foundation

/// A local capability. Only a direct action in the companion can put a non-demo
/// summary in this store. The wire protocol has no method to change permissions.
public final class AgentShare: @unchecked Sendable {
    public struct Grant: Sendable {
        public let data: Rollup
        public let goal: Goal
        public let expires: ContinuousClock.Instant?
        public let id: UUID
        public let progress: FollowUp?
        public let allowedTools: Set<String>
    }
    public struct ReadEvent: Sendable {
        public let tool: String
        public let allowed: Bool
        public let time: Date
    }
    public static let lifetime: Duration = .seconds(900)
    private let lock = NSLock()
    private var active: Grant?
    private var dashboard: BoardAccess?
    // A device lease additionally binds a read to one atomic file generation.
    // This is tested when resolving a tool and again before returning its result.
    private var current: (@Sendable () -> Bool)?
    private var events = [ReadEvent]()
    private func expireLocked() {
        if let end = active?.expires, now() >= end || current?() == false {
            active = nil
            dashboard = nil
            current = nil
            events.removeAll()
        }
    }
    /// No arguments, results, labels or client input are retained. Bound even a noisy client.
    @discardableResult
    func record(_ tool: String, for id: UUID, allowed: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        expireLocked()
        guard let grant = active, grant.id == id, BoardTools.allNames.contains(tool),
              !allowed || grant.allowedTools.contains(tool) else { return false }
        if !grant.data.demo {
            if events.count == 20 { events.removeFirst() }
            events.append(ReadEvent(tool: tool, allowed: allowed, time: Date()))
        }
        return true
    }
    public var recentReads: [ReadEvent] {
        lock.lock()
        defer { lock.unlock() }
        expireLocked()
        return events
    }
    private let now: @Sendable () -> ContinuousClock.Instant
    public init(clock: @escaping @Sendable () -> ContinuousClock.Instant = { .now }) {
        now = clock
    }
    @discardableResult
    public func allow(_ data: Rollup, goal: Goal, progress: FollowUp? = nil, through deadline: ContinuousClock.Instant? = nil,
                      tools: Set<String> = Coach.toolNames,
                      whileCurrent: (@Sendable () -> Bool)? = nil) -> UUID {
        authorize(data, goal: goal, progress: progress, through: deadline, tools: tools,
                  whileCurrent: whileCurrent, boards: nil)
    }

    @discardableResult
    func authorize(_ data: Rollup, goal: Goal, progress: FollowUp?, through deadline: ContinuousClock.Instant?,
                   tools: Set<String>, whileCurrent: (@Sendable () -> Bool)?, boards: BoardAccess?,
                   reviewedBoardMonths: [String]? = nil) -> UUID {
        lock.lock()
        defer { lock.unlock() }
        let id = UUID()
        events.removeAll()
        active = nil
        current = nil
        dashboard = nil
        let boardTools = tools.intersection(BoardTools.names)
        guard !tools.isEmpty, tools.isSubset(of: BoardTools.allNames), whileCurrent?() != false else { return id }
        if !boardTools.isEmpty {
            guard let boards, boards.facts.currency == data.currency, boards.facts.sample == data.demo,
                  boards.historicalMonths == data.months, boards.facts.accounts == data.accountCount,
                  boards.facts.months.map(\.month) == (reviewedBoardMonths ?? data.months),
                  !boardTools.contains(BoardTools.publish)
                      || (boardTools.contains(BoardTools.progress) && (data.demo || boards.persist != nil))
            else { return id }
            dashboard = boards
        }
        current = whileCurrent
        let cap = now().advanced(by: Self.lifetime)
        active = Grant(
            data: data, goal: goal, expires: data.demo ? nil : min(deadline ?? cap,cap), id: id,
            progress: progress, allowedTools: tools)
        return id
    }
    /// Deliberately separate from --mcp so an existing read-only installation
    /// never turns into a writer. Every invocation starts with fresh fake data.
    public func allowDashboardExample() throws {
        var book = Notebook(.agentExample)
        try book.publish(BoardRequest(.example(english: true, ending: "2026-11")))
        authorize(Rollup(try book.book), goal: book.goal, progress: nil, through: nil,
                  tools: BoardTools.allNames, whileCurrent: nil, boards: try BoardAccess(notebook: book))
    }
    /// Serial with revocation. A caller cannot substitute another grant between
    /// verifying the selection and committing the version-bound write.
    func boardCall(_ name: String, args: Payload, id: UUID) throws -> Payload {
        lock.lock()
        defer { lock.unlock() }
        expireLocked()
        guard let grant = active, grant.id == id, grant.allowedTools.contains(name),
              BoardTools.names.contains(name), var access = dashboard else { throw BoardError.closed }
        let result = try access.call(name, args, grant: grant)
        dashboard = access
        expireLocked()
        guard active?.id == id else { throw BoardError.closed }
        return result
    }
    public func revoke() {
        lock.lock()
        defer { lock.unlock() }
        active = nil
        dashboard = nil
        current = nil
        events.removeAll()
    }
    public var grant: Grant? {
        lock.lock()
        defer { lock.unlock() }
        expireLocked()
        return active
    }
}

public typealias Payload = [String: Any]

public enum Coach {
    public static let toolNames = Set(tools.compactMap { $0["name"] as? String })
    static func object(_ properties: Payload) -> Payload {
        ["type": "object", "additionalProperties": false, "properties": properties]
    }
    static func tool(_ name: String, _ description: String, _ properties: Payload = [:], required: [String] = [])
        -> Payload
    {
        var schema = object(properties)
        if !required.isEmpty { schema["required"] = required }
        return [
            "name": name, "description": description, "inputSchema": schema,
            "annotations": [
                "readOnlyHint": true, "openWorldHint": false, "idempotentHint": true, "destructiveHint": false,
            ],
        ]
    }
    static var planArgs: Payload {
        [
            "target_minor": [
                "type": "integer", "minimum": Goal.allowed.lowerBound, "maximum": Goal.allowed.upperBound,
                "description": "Monthly goal in minor units. Defaults to the owner's goal.",
            ],
            "protect": [
                "type": "array", "items": ["type": "string", "enum": Cluster.allCases.map(\.id)],
                "description": "Additional categories to protect. Existing protections cannot be removed.",
                "uniqueItems": true, "maxItems": Cluster.allCases.count,
            ],
        ]
    }
    public static var tools: [Payload] {
        [
            tool(
                "spending_clusters",
                "Read six months of net expenses, purchase counts and category changes. Amounts in minor units. Check partial coverage before drawing conclusions."
            ),
            tool(
                "explain_changes",
                "Decompose spending changes between two three-month periods into visit frequency, ticket size / mix and refunds. These are descriptive effects, not evidence of price changes."
            ),
            tool(
                "recurring_costs",
                "List monthly patterns and price-change candidates by category. No merchant names. A pattern does not prove a subscription."
            ),
            tool(
                "compare_strategies",
                "Compare three intensities for the same monthly goal. Check gaps and out-of-sample months. Does not change any limit.",
                planArgs),
            tool(
                "simulate_habit",
                "Test an explicit monthly purchase count cap, including the cost of each substitute. This is a standalone alternative. Do not add it to the savings plan. A temporary preview appears in the companion.",
                [
                    "category": ["type": "string", "enum": Habit.types.map(\.id)],
                    "monthly_cap": ["type": "integer", "minimum": 0, "maximum": Habit.maximum],
                    "replacement_minor": [
                        "type": "integer", "minimum": 0, "maximum": Habit.costRange.upperBound,
                        "description":
                            "Assumed replacement cost per skipped purchase in minor units. State the assumption.",
                    ],
                ], required: ["category", "monthly_cap", "replacement_minor"]),
            tool(
                "simulate_savings",
                "Simulate a monthly goal and optional extra protections. Show how the proposed limits would have behaved in the next three historical months. A temporary preview appears in the companion, subject to owner approval.",
                planArgs.merging(["pace": ["type": "string", "enum": Pace.allCases.map(\.id)]]) { $1 }),
            tool(
                "plan_progress",
                "Compare the latest accepted limits against observed spending in their target month. Only owner-confirmed closed months have a final difference. No transaction details or changes."
            ),
            tool(
                "optimize_routine",
                "Find the fewest monthly swaps that meet the owner's goal in every training month, then test on three held-out months. Provide the maximum substitutions and per-swap alternative cost for each allowed category. State assumptions explicitly, never add to another plan.",
                [
                    "maximum_swaps": ["type": "integer", "minimum": 1, "maximum": 24],
                    "options": [
                        "type": "array", "minItems": 1, "maxItems": 5,
                        "items": [
                            "type": "object", "additionalProperties": false,
                            "properties": [
                                "category": ["type": "string", "enum": Habit.types.map(\.id)] as Payload,
                                "max_swaps": ["type": "integer", "minimum": 1, "maximum": 12] as Payload,
                                "replacement_minor": [
                                    "type": "integer", "minimum": 0, "maximum": Habit.costRange.upperBound,
                                ] as Payload,
                            ],
                            "required": ["category", "max_swaps", "replacement_minor"],
                        ] as Payload,
                    ] as Payload,
                ], required: ["options", "maximum_swaps"]),
        ]
    }

    public static func constraints(_ g: Goal) -> Payload {
        ["target_minor": g.target, "pace": g.pace.id, "protect": g.protect.map(\.id).sorted()]
    }
    public static func explain(_ p: Plan) -> Payload {
        var out = constraints(p.goal)
        guard p.observed else {
            out["status"] = "insufficient_history"
            return out
        }
        out["status"] = p.gap > 0 ? "shortfall" : "modeled"
        out["planned_minor"] = p.planned
        out["gap_minor"] = p.gap
        out["simulated_minor"] = p.replay
        out["simulated_average_minor"] = p.average
        out["months_at_goal"] = p.hits
        out["steps"] = p.steps.map { step -> Payload in
            [
                "category": step.id, "baseline_minor": step.baseline, "cap_minor": step.cap,
                "cut_minor": step.reduction,
                "max_percent": step.percent, "simulated_minor": step.replay,
            ]
        }
        return out
    }

    static func goal(_ args: Payload, owner: Goal, pace: Bool) -> Goal? {
        let allowed: Set<String> = pace ? ["target_minor", "protect", "pace"] : ["target_minor", "protect"]
        guard Set(args.keys).isSubset(of: allowed) else { return nil }
        var g = owner
        if let n = args["target_minor"] {
            guard let number = n as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                let value = n as? Int, Goal.allowed.contains(value)
            else { return nil }
            g.target = value
        }
        if let p = args["protect"] {
            guard let list = p as? [String], list.count <= Cluster.allCases.count, Set(list).count == list.count
            else { return nil }
            for item in list {
                guard let c = Cluster(rawValue: item) else { return nil }
                g.protect.insert(c)
            }
        }
        if let p = args["pace"] {
            guard let label = p as? String, let value = Pace(rawValue: label) else { return nil }
            g.pace = value
        }
        return g
    }
    static func reply(_ name: String, args: Payload, grant: AgentShare.Grant) -> (
        output: Payload, proposal: Goal?, habit: Habit?, routine: Routine?
    )? {
        guard grant.allowedTools.contains(name) else { return nil }
        let d = grant.data
        var output: Payload = [
            "source": d.demo ? "fictional_demo" : "local_import",
            "currency": d.currency, "scale": 100, "months": d.months,
            "coverage": "selected accounts in one currency, completeness not verified",
            "accounts": d.accountCount, "accounts_with_observations": d.observedAccounts,
            "missing_account_months": d.missingAccountMonths,
            "months_with_purchases": d.observedMonths, "owner_constraints": constraints(grant.goal),
            "excluded": [
                "pending_rows": d.pending, "review_rows": d.review, "duplicate_rows": d.duplicates,
                "outside_window_rows": d.outside,
            ],
            "unclassified_in_window": d.unclassified,
        ]
        var proposal: Goal?
        var habit: Habit?
        var routine: Routine?
        let simulation = ["simulate_savings", "compare_strategies", "simulate_habit", "optimize_routine"].contains(
            name)
        // A diagnostic read has no need to identify the owner's savings goal.
        if !simulation && name != "plan_progress" { output.removeValue(forKey: "owner_constraints") }
        if !simulation && !args.isEmpty { return nil }
        switch name {
        case "optimize_routine":
            func integer(_ value: Any?) -> Int? {
                guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
                return value as? Int
            }
            guard args.count == 2, let max = integer(args["maximum_swaps"]),
                let inputs = args["options"] as? [Payload],
                (1...Habit.types.count).contains(inputs.count)
            else { return nil }
            var options = [Substitute]()
            for input in inputs {
                guard input.count == 3, let raw = input["category"] as? String, let cat = Cluster(rawValue: raw),
                    let swaps = integer(input["max_swaps"]), let cost = integer(input["replacement_minor"])
                else { return nil }
                options.append(Substitute(cat, maximum: swaps, cost: cost))
            }
            let test = Routine(options: options, maximum: max)
            guard test.valid else { return nil }
            if !grant.goal.protect.isDisjoint(with: options.map(\.category)) {
                output["status"] = "protected"
            } else if let result = d.optimize(test, goal: grant.goal) {
                output["status"] = result.covered ? "training_target_reached" : "training_shortfall"
                output["method"] =
                    "Choose swaps using first three months. Replace up to the selected count at the month's mean ticket, capped by net costs, subtract substitute costs. Replay only on final three months. Never stack scenarios."
                output["swaps"] = result.count
                output["training_floor_minor"] = result.trainingMinimum
                output["test_months"] = Array(d.months.suffix(3))
                output["test_net_minor"] = result.net
                output["test_average_minor"] = result.average
                output["test_minimum_minor"] = result.weakest
                output["test_months_at_goal"] = result.hits
                output["changes"] = result.changes.map { change -> Payload in
                    [
                        "category": change.id, "swaps": change.count, "replacement_minor": change.substitute.cost,
                        "observed_swaps": change.months.map(\.omitted), "effects_minor": change.months.map(\.effect),
                    ]
                }
                output["tradeoffs"] = result.frontier.map { ["swaps": $0.count, "training_floor_minor": $0.minimum] }
                routine = test
            } else {
                output["status"] = "insufficient_history"
            }
        case "plan_progress":
            guard let progress = grant.progress else {
                output["status"] = "no_commitment"
                break
            }
            output["status"] = progress.state.rawValue
            output["target_month"] = progress.month
            output["history_through"] = progress.through
            output["accepted_target_minor"] = progress.goal.target
            output["missing_target_accounts"] = progress.missing
            output["unresolved_target_rows"] = progress.unresolved
            output["interpretation"] =
                "Difference to prior category baselines only. Positive means lower spending. Never claim a cash balance, causation or guaranteed savings. 'example' is synthetic."
            output["baseline_minus_observed_minor"] = progress.difference.map { $0 as Any } ?? NSNull()
            output["limits"] = progress.lines.map { line -> Payload in
                [
                    "category": line.id.id, "cap_minor": line.limit.cap, "baseline_minor": line.limit.baseline,
                    "recorded_net_minor": progress.state == .waiting || progress.missing > 0
                        ? NSNull() as Any : line.spent as Any,
                ]
            }
        case "spending_clusters":
            func reported(_ values: [Int]) -> [Any] {
                values.indices.map { d.observedAccounts[$0] == 0 ? NSNull() as Any : values[$0] as Any }
            }
            output["total_net_minor"] = reported(d.totals)
            output["quick_checks"] = d.quickChecks.filter { !grant.goal.protect.contains($0.category) }.map {
                check -> Payload in
                [
                    "category": check.category.id, "first_month": check.firstMonth, "last_month": check.lastMonth,
                    "purchases": check.purchases, "replace_count": check.count, "low_minor": check.lower,
                    "high_minor": check.upper,
                ]
            }
            output["quick_method"] =
                "For short histories: range for replacing the specified count across the entire observed slice. Cheapest through most expensive purchases, capped by category net. Deduct substitute cost per purchase. Not a monthly estimate."

            output["categories"] = d.categories.map { b -> Payload in
                [
                    "category": b.id, "net_minor": reported(b.net), "purchases": reported(b.purchases),
                    "change_in_monthly_average_minor": d.canCompare ? b.change as Any : NSNull(),
                ]
            }
        case "explain_changes":
            output["period"] =
                "Last three months minus first three, totals. Changes in average basket may reflect product mix."
            output["comparable"] = d.canCompare
            let breakdown: [Payload] = d.categories.compactMap { b -> Payload? in
                guard d.canCompare, let x = b.drivers else { return nil }
                return [
                    "category": b.id, "counts": [x.countBefore, x.countAfter],
                    "average_ticket_minor": [x.basketBefore, x.basketAfter],
                    "frequency_effect_minor": x.visits, "ticket_mix_effect_minor": x.ticket,
                    "refund_effect_minor": x.refunds,
                    "net_change_minor": x.visits + x.ticket + x.refunds,
                ]
            }
            output["effects"] = breakdown
            output["excluded_categories"] = d.categories.filter { !d.canCompare || $0.drivers == nil }.map(\.id)
        case "recurring_costs":
            output["monthly_patterns_minor"] = d.repeatCost
            output["patterns"] = d.repeats.map { r -> Payload in
                [
                    "category": r.category.id, "months": r.months, "latest_minor": r.current,
                    "possible_change_minor": r.change,
                ]
            }
        case "simulate_habit":
            func integer(_ key: String) -> Int? {
                guard let n = args[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
                return n as? Int
            }
            guard args.count == 3, let raw = args["category"] as? String, let cat = Cluster(rawValue: raw),
                let count = integer("monthly_cap"), let replacement = integer("replacement_minor")
            else { return nil }
            let experiment = Habit(category: cat, keep: count, replacement: replacement)
            guard experiment.valid else { return nil }
            if grant.goal.protect.contains(cat) {
                output["status"] = "protected"
            } else if let t = d.trial(experiment, for: grant.goal) {
                output["status"] = "simulated"
                output["method"] =
                    "Latest three historical months. Avoided costs use the month's average basket, capped by net spending. Negative effects mean higher cost. Standalone scenario only. Never stack with another plan."
                output["category"] = cat.id
                output["monthly_cap"] = count
                output["assumed_replacement_each_minor"] = replacement
                output["test_months"] = Array(d.months.suffix(3))
                output["monthly_effect_minor"] = t.average
                output["max_cap_hitting_goal_in_all_three"] = t.maxKeepAtGoal.map { $0 as Any } ?? NSNull()
                output["simulation"] = t.months.map { row -> Payload in
                    [
                        "purchases": row.purchases, "omitted": row.omitted, "avoided_minor": row.avoided,
                        "replacement_minor": row.extra, "effect_minor": row.effect,
                    ]
                }
                habit = experiment
            } else {
                output["status"] = "insufficient_history"
            }
        case "simulate_savings", "compare_strategies":
            guard let g = goal(args, owner: grant.goal, pace: name == "simulate_savings") else { return nil }
            output["method"] =
                "Use only the first three months to select limits on typical discretionary spending. Last three months simulate spend above each limit capped by its reduction rate. Hypothetical, no savings or forecasts guaranteed."
            output["test_months"] = Array(d.months.suffix(3))
            if name == "simulate_savings" {
                let plan = d.plan(g)
                output["plan"] = explain(plan)
                if plan.observed { proposal = g }
            } else {
                output["strategies"] = Pace.allCases.map { p in
                    explain(d.plan(Goal(target: g.target, pace: p, protect: g.protect)))
                }
            }
        default: return nil
        }
        return (output, proposal, habit, routine)
    }
}
