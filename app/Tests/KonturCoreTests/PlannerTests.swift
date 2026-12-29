import XCTest

@testable import KonturCore

final class PlannerTests: XCTestCase {
    let demo = Book.demo(ending: "2025-01")

    func testCalendarCrossesYearAndNormalizes() {
        XCTAssertEqual(demo.months, ["2024-08", "2024-09", "2024-10", "2024-11", "2024-12", "2025-01"])
        XCTAssertEqual(Book.shift("2024-00", 1), "")
        XCTAssertEqual(Book.shift("2023-10", 6), "2024-04")
    }
    func testRollupAndNetting() {
        XCTAssertEqual(demo.pending, 1)
        XCTAssertEqual(demo.monthTotals, [212612, 214318, 249357, 218868, 255105, 234879])
        XCTAssertEqual(Rollup(demo).categories.first { $0.category == .shopping }?.net[4], 10300)
        XCTAssertTrue(demo.expenses.allSatisfy { [.purchase, .refund].contains($0.kind) })
        XCTAssertEqual(demo.recurring().count, 8)
        XCTAssertEqual(demo.recurring().first?.difference, 300)
        XCTAssertEqual(demo.recurring().first?.merchant, "Musiq")
    }
    func testDiscretionaryOnly() {
        let d = Rollup(demo)
        let p = d.plan(Goal())
        XCTAssertEqual(p.steps.map(\.category), [.takeaway, .shopping, .dining])
        XCTAssertEqual(p.planned, 16200)
        XCTAssertEqual(p.replay, [15570, 12852, 21126])
        XCTAssertEqual(p.hits, 2)
        XCTAssertEqual(p.average, 16516)
        XCTAssertEqual(p.steps[1].replay[1], 0)
        XCTAssertEqual(d.plan(Goal(pace: .gentle)).gap, 4500)
        XCTAssertFalse(d.plan(Goal(protect: Set(Cluster.allCases))).steps.count > 0)
    }
    func testNoFutureLeakage() {
        let original = Rollup(demo).plan(Goal())
        var altered = demo
        let lastMonths = demo.months.suffix(3)
        for i in altered.rows.indices where lastMonths.contains(altered.rows[i].month) {
            let r = altered.rows[i]
            altered.rows[i] = Entry(
                id: r.id, date: r.date, amount: r.amount / 12, merchant: r.merchant, category: r.category,
                kind: r.kind)
        }
        let result = Rollup(altered).plan(Goal())
        XCTAssertEqual(result.steps.map(\.cap), original.steps.map(\.cap))
        XCTAssertEqual(result.steps.map(\.category), original.steps.map(\.category))
        XCTAssertEqual(result.hits, 0)
        XCTAssertEqual(result.replay, [0, 0, 0])
    }
    func testDriversReconcile() {
        let d = Rollup(demo)
        for b in d.categories {
            guard let x = b.drivers else { continue }
            XCTAssertEqual(
                x.visits + x.ticket + x.refunds, b.net.suffix(3).reduce(0, +) - b.net.prefix(3).reduce(0, +))
        }
        let delivery = d.categories.first { $0.category == .takeaway }?.drivers
        XCTAssertEqual(delivery?.countBefore, 24)
        XCTAssertEqual(delivery?.countAfter, 30)
        XCTAssertEqual(d.categories.first { $0.category == .shopping }?.drivers?.refunds, -4200)
    }
    func testIncompleteMonthsNeverProducePlan() {
        var gap = demo
        gap.rows.removeAll { $0.month == "2024-12" }
        let d = Rollup(gap)
        XCTAssertEqual(d.observedMonths, 5)
        XCTAssertFalse(d.plan(Goal()).observed)
        XCTAssertTrue(d.plan(Goal()).steps.isEmpty)
    }
    func testPlansRespectLocksAndBounds() {
        let d = Rollup(demo)
        for target in [100, 900, 10000, 15000, 25000, 5_000_000] {
            for mode in Pace.allCases {
                for protect in [Set<Cluster>(), [.shopping, .coffee], [.takeaway, .dining, .travel, .taxi]] {
                    let goal = Goal(target: target, pace: mode, protect: protect)
                    let result = d.plan(goal)
                    XCTAssertEqual(result.steps.count, Set(result.steps.map(\.category)).count)
                    for s in result.steps {
                        XCTAssertFalse(protect.contains(s.category))
                        XCTAssertTrue(s.category.adjustable)
                        XCTAssertGreaterThanOrEqual(s.cap, 0)
                        XCTAssertLessThanOrEqual(s.percent, mode.percent)
                        let b = d.categories.first { $0.category == s.category }!
                        for (amount, net) in zip(s.replay, b.net.suffix(3)) {
                            XCTAssertTrue((0...max(0, net) * s.percent / 100).contains(amount))
                            XCTAssertLessThanOrEqual(amount, max(0, net - s.cap))
                        }
                    }
                }
            }
        }
    }
    func testClassificationAndCorrection() {
        XCTAssertEqual(Cluster.infer("Café am Park"), .coffee)
        XCTAssertEqual(Cluster.infer("TAXIdriver"), .other)
        XCTAssertEqual(Cluster.infer("Cafe Restaurant"), .other)
        var edit = demo
        edit.assign("musiq", to: .other)
        XCTAssertEqual(edit.recurring().count, 7)
        XCTAssertEqual(edit.monthTotals, demo.monthTotals)
    }
}
