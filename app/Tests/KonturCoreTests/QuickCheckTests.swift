import XCTest

@testable import KonturCore

final class QuickCheckTests: XCTestCase {
    func testShortStatement() throws {
        let sample = (1...8).map { "u\($0),2025-05-0\($0),-\(8+$0),EUR,Bistro,purchase" }.joined(separator: "\n")
        let header = "id,date,amount,currency,merchant,kind\n"
        let d = Rollup(try Importer.parse(Data((header + sample).utf8)))
        XCTAssertFalse(d.canCompare)
        let check = try XCTUnwrap(d.quickChecks.first)
        XCTAssertEqual(check.count, 2)
        XCTAssertEqual(check.effect(cost: 500), 900...2100)
        XCTAssertEqual(check.effect(cost: 1600), (-1300)...(-100))
        XCTAssertNil(check.effect(cost: -100))
        let refund = Rollup(try Importer.parse(Data((header + sample + "\nr,2025-05-22,90,EUR,Bistro,refund").utf8)))
        XCTAssertEqual(refund.quickChecks.first?.lower, 0)
        XCTAssertEqual(refund.quickChecks.first?.upper, 1000)
        let share = AgentShare()
        share.allow(d, goal: Goal(protect: [.dining]))
        let reply = try XCTUnwrap(Coach.reply("spending_clusters", args: [:], grant: XCTUnwrap(share.grant)))
        XCTAssertEqual((reply.output["quick_checks"] as? [Payload])?.count, 0)
    }
    func testUnknownMerchantsCanBeResolvedAfterFirstLoad() throws {
        var p = Portfolio(
            try Importer.parse(Data("date,amount,merchant,currency\n2025-04-01,-8.90,Unknown,EUR".utf8)))
        let original = try p.book("EUR")
        XCTAssertTrue(original.expenses.isEmpty)
        XCTAssertEqual(original.review, 1)
        try p.resolve(original.rows[0].id, as: .purchase, category: .coffee)
        let corrected = try p.book("EUR")
        XCTAssertEqual(corrected.monthTotals.last, 890)
        XCTAssertEqual(corrected.missingAccountMonths, 5)
        XCTAssertTrue(Rollup(corrected).quickChecks.isEmpty)
    }
}
