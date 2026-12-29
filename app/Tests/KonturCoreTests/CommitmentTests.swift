import XCTest

@testable import KonturCore

final class CommitmentTests: XCTestCase {
    func book(_ rows: String, through: String = "2026-08") throws -> Book {
        try Importer.parse(Data(("id,date,amount,currency,merchant,kind\n" + rows).utf8), through: through)
    }
    func notebook() throws -> Notebook {
        let source = (1...6).map { "r\($0),2026-0\($0)-04,-10\($0),EUR,Cafe,purchase" }.joined(separator: "\n")
        var n = Notebook(try book(source))
        n.goal = Goal(target: 2000)
        try n.pin(lastClosed: "2026-06")
        return n
    }
    func testNoRefitOrPrematureSuccess() throws {
        var n = try notebook()
        let decision = try XCTUnwrap(n.matching.first)
        let id = n.portfolio.accounts[0].id
        let limits = decision.limits
        XCTAssertEqual(decision.month, "2026-08")
        XCTAssertEqual(limits.first?.baseline, 10200)
        n.goal = Goal(target: 5000)
        XCTAssertThrowsError(try n.pin(lastClosed: "2026-06"))
        XCTAssertEqual(try decision.progress(n.portfolio).state, .waiting)
        try n.portfolio.merge(book("late,2026-08-01,-72,EUR,Cafe,purchase"), into: id)
        XCTAssertEqual(try decision.progress(n.portfolio, lastClosed: "2026-07", preview: true).state, .tracking)
        XCTAssertThrowsError(try n.confirm(decision.id, lastClosed: "2026-07"))
        XCTAssertNil(try decision.progress(n.portfolio, lastClosed: "2026-08").difference)
        try n.confirm(decision.id, lastClosed: "2026-08")
        let result = try n.matching[0].progress(n.portfolio, lastClosed: "2026-08")
        XCTAssertEqual(result.goal.target, 2000)
        XCTAssertEqual(result.difference, 3000)
        XCTAssertEqual(result.state, .checked)
        try n.portfolio.merge(book("v2,2026-08-03,-9,EUR,Cafe,purchase"), into: id)
        XCTAssertEqual(try n.matching[0].progress(n.portfolio, lastClosed: "2026-08").state, .changed)
        XCTAssertNil(try n.matching[0].progress(n.portfolio, lastClosed: "2026-08").difference)
        try n.confirm(decision.id, lastClosed: "2026-08")
        XCTAssertEqual(try n.matching[0].progress(n.portfolio, lastClosed: "2026-08").difference, 2100)
        XCTAssertEqual(n.matching[0].limits, limits)
        XCTAssertThrowsError(try n.cancel(decision.id, lastClosed: "2026-08"))
    }
    func testExcludePendingAndUnknown() throws {
        var n = try notebook()
        let id = n.portfolio.accounts[0].id
        try n.portfolio.merge(
            book(
                "a,2026-08-01,-5,EUR,Cafe,purchase\nb,2026-08-03,-99,EUR,Cafe,pending\nc,2026-08-15,100,EUR,Cafe,review\nd,2026-08-20,-30,EUR,Cafe,transfer"
            ), into: id)
        let result = try n.matching[0].progress(n.portfolio, lastClosed: "2026-08")
        XCTAssertEqual(result.lines[0].spent, 500)
        XCTAssertEqual(result.state, .partial)
        XCTAssertEqual(result.unresolved, 2)
        XCTAssertThrowsError(try n.confirm(n.matching[0].id, lastClosed: "2026-08"))
        try n.portfolio.add(book("d,2026-08-02,-150,EUR,Market,purchase"), name: "One more")
        XCTAssertTrue(n.matching.isEmpty)
        try n.select("EUR", account: id)
        XCTAssertEqual(n.matching.count, 1)
    }
    func testSimulationIsSyntheticOnly() throws {
        var n = Notebook(.demo())
        try n.pin()
        XCTAssertEqual(try n.matching[0].progress(n.portfolio, preview: true).state, .example)
        XCTAssertThrowsError(try n.confirm(n.matching[0].id))
    }
}
