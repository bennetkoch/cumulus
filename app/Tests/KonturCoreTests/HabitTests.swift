import XCTest

@testable import KonturCore

final class HabitTests: XCTestCase {
    private let d = Rollup(.demo())
    func testAgentExampleMatchesPublishedCalendarWithoutFreezingTheApp() throws {
        let report = Rollup(.agentExample)
        XCTAssertEqual(report.months, ["2026-06", "2026-07", "2026-08", "2026-09", "2026-10", "2026-11"])
        let option = Habit(category: .takeaway, keep: 4, replacement: 600)
        XCTAssertEqual(try XCTUnwrap(report.trial(option, for: Goal())).average, 10698)
        XCTAssertEqual(Book.demo().months.last, Book.previousMonth)
    }

    func testSubstitutionAndInverse() throws {
        let option = Habit(category: .takeaway, keep: 4, replacement: 600)
        let t = try XCTUnwrap(d.trial(option, for: Goal()))
        XCTAssertEqual(t.months.map(\.omitted), [6, 5, 7])
        XCTAssertEqual(t.months.map(\.extra), [3600, 3000, 4200])
        XCTAssertEqual(t.months.map(\.effect), [11130, 8855, 12110])
        XCTAssertEqual(t.average, 10698)
        XCTAssertEqual(t.maxKeepAtGoal, 0)
        XCTAssertEqual(d.trial(option, for: Goal(target: 8800))?.maxKeepAtGoal, 4)
        XCTAssertNil(d.trial(option, for: Goal(target: 17000))?.maxKeepAtGoal)
    }
    func testRefusingAndCapping() throws {
        XCTAssertNil(d.trial(Habit(category: .shopping, keep: 1, replacement: 0), for: Goal(protect: [.shopping])))
        XCTAssertNil(d.trial(Habit(category: .home, keep: 0, replacement: 0), for: Goal()))
        XCTAssertNil(d.trial(Habit(category: .coffee, keep: -1, replacement: 0), for: Goal()))
        XCTAssertNil(d.trial(Habit(category: .coffee, keep: 0, replacement: -1), for: Goal()))
        let t = try XCTUnwrap(d.trial(Habit(category: .shopping, keep: 0, replacement: 0), for: Goal()))
        XCTAssertEqual(t.months[1].avoided, 10300)
        let costly = try XCTUnwrap(d.trial(Habit(category: .coffee, keep: 2, replacement: 3000), for: Goal()))
        XCTAssertLessThan(costly.average, 0)
        XCTAssertNil(costly.maxKeepAtGoal)
    }
    func testToolHonorsOwner() throws {
        let share = AgentShare()
        share.allow(d, goal: Goal(protect: [.takeaway]))
        let grant = try XCTUnwrap(share.grant)
        let args: Payload = ["category": "takeaway", "monthly_cap": 4, "replacement_minor": 600]
        let answer = try XCTUnwrap(Coach.reply("simulate_habit", args: args, grant: grant))
        XCTAssertNil(answer.habit)
        XCTAssertEqual(answer.output["status"] as? String, "protected")
        XCTAssertNil(
            Coach.reply(
                "simulate_habit", args: ["category": "shopping", "monthly_cap": true, "replacement_minor": 0],
                grant: grant))
    }
}
