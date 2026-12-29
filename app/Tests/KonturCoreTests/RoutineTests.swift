import XCTest

@testable import KonturCore

final class RoutineTests: XCTestCase {
    func testExactMinimumAndHoldout() throws {
        let d = Rollup(.demo())
        let result = try XCTUnwrap(d.optimize(.example, goal: Goal()))
        XCTAssertEqual(result.changes.map(\.count), [3, 6])
        XCTAssertEqual(result.changes.map(\.id), ["dining", "takeaway"])
        XCTAssertEqual(result.count, 9)
        XCTAssertEqual(result.trainingMinimum, 15370)
        XCTAssertTrue(result.covered)
        XCTAssertEqual(result.net, [18455, 18976, 19800])
        XCTAssertEqual(result.average, 19077)
        XCTAssertEqual(result.weakest, 18455)
        XCTAssertEqual(result.hits, 3)
        var reduced = Routine.example
        reduced.maximum = 8
        let alt = try XCTUnwrap(d.optimize(reduced, goal: Goal()))
        XCTAssertFalse(alt.covered)
        XCTAssertEqual(alt.trainingMinimum, 13686)
        XCTAssertTrue(
            zip(result.frontier, result.frontier.dropFirst()).allSatisfy { a, b in
                a.minimum < b.minimum && a.count < b.count
            })
        var modified = Book.demo()
        let period = Set(modified.months.suffix(3))
        for i in modified.rows.indices {
            let r = modified.rows[i]
            if period.contains(r.month), [.dining, .takeaway].contains(r.category) {
                modified.rows[i] = Entry(
                    id: r.id, date: r.date, amount: -1, merchant: r.merchant, category: r.category, kind: r.kind)
            }
        }
        let retest = try XCTUnwrap(Rollup(modified).optimize(.example, goal: Goal()))
        XCTAssertEqual(retest.changes.map(\.count), result.changes.map(\.count))
        XCTAssertEqual(retest.changes.map(\.id), result.changes.map(\.id))
        XCTAssertEqual(retest.frontier, result.frontier)
        XCTAssertEqual(retest.hits, 0)
        XCTAssertLessThan(retest.average, 0)
    }
    func testRejections() throws {
        let d = Rollup(.demo())
        let x = Substitute(.coffee, maximum: 4, cost: 120)
        XCTAssertNil(d.optimize(Routine(options: [x, x], maximum: 5), goal: Goal()))
        XCTAssertNil(d.optimize(.example, goal: Goal(protect: [.coffee])))
        let high = Routine(options: [.init(.takeaway, maximum: 6, cost: 10000)], maximum: 5)
        XCTAssertEqual(d.optimize(high, goal: Goal())?.count, 0)
        let store = AgentShare()
        store.allow(d, goal: Goal())
        let grant = try XCTUnwrap(store.grant)
        let option: Payload = ["category": "coffee", "max_swaps": 3, "replacement_minor": 100]
        for invalid: Payload in [
            ["maximum_swaps": true, "options": [option]], ["maximum_swaps": 1, "options": [option, option]],
            ["maximum_swaps": 1, "options": [["category": "coffee", "max_swaps": false, "replacement_minor": 100]]],
            ["maximum_swaps": 1, "options": [option], "account": "any"],
        ] { XCTAssertNil(Coach.reply("optimize_routine", args: invalid, grant: grant)) }
    }
}
