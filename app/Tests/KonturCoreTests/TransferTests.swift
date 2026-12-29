import XCTest

@testable import KonturCore

final class TransferTests: XCTestCase {
    func book(_ rows: String) throws -> Book {
        try Importer.parse(Data(("id,date,amount,currency,merchant,kind\n" + rows).utf8))
    }
    func testMustBeUnambiguousInBothDirections() throws {
        var p = Portfolio(try book("out,2025-02-27,-24,EUR,Uncategorized,review"))
        let other = try p.add(book("in,2025-03-02,24,EUR,Somewhere,review"), name: "Card")
        let first = try XCTUnwrap(p.book("EUR").transfers().first)
        XCTAssertEqual(try p.book("EUR").review, 2)
        var ambiguous = p
        try ambiguous.merge(book("in2,2025-03-01,24,EUR,Elsewhere,review"), into: other)
        XCTAssertTrue(try ambiguous.book("EUR").transfers().isEmpty)
        XCTAssertThrowsError(try ambiguous.confirmTransfer(first, currency: "EUR"))
        XCTAssertEqual(try ambiguous.book("EUR").review, 3)
        try p.confirmTransfer(first, currency: "EUR")
        XCTAssertTrue(try p.book("EUR").rows.allSatisfy { $0.kind == .transfer })
        XCTAssertEqual(try p.book("EUR").review, 0)
        XCTAssertThrowsError(try p.confirmTransfer(first, currency: "EUR"))
    }
    func testRuleScopeAndUndo() throws {
        var p = Portfolio(try book("a,2025-01-01,-11,EUR,Artist,review"))
        let id = p.accounts[0].id
        let row = try XCTUnwrap(p.book("EUR").rows.first)
        try p.resolve(row.id, as: .purchase, category: .shopping, remember: true)
        try p.merge(
            book(
                "b,2025-01-03,-14,EUR,ARTIST,review\nc,2025-01-04,13,EUR,Artist,review\n,2025-01-05,-12,EUR,Artist,review"
            ), into: id)
        try p.add(book("d,2025-01-02,-9,EUR,Artist,review"), name: "Card")
        let result = try p.book("EUR")
        XCTAssertEqual(result.expenses.map(\.category), [.shopping, .shopping])
        XCTAssertEqual(result.review, 3)
        try p.forgetRules(id)
        XCTAssertEqual(try p.book("EUR").expenses.count, 1)
        XCTAssertEqual(try p.book("EUR").review, 4)
    }
    func testRetrievingOldGroup() throws {
        func purchases(_ prefix: String, _ amount: Int) throws -> Book {
            try book(
                (1...6).map { "\(prefix)\($0),2025-0\($0)-12,-\(amount+$0),EUR,Cafe,purchase" }.joined(
                    separator: "\n"))
        }
        var n = Notebook(try purchases("x", 210))
        try n.portfolio.add(purchases("y", 180), name: "Two")
        try n.pin(lastClosed: "2025-06")
        let frozen = n.matching[0]
        try n.portfolio.add(purchases("z", 500), name: "Three")
        XCTAssertTrue(n.matching.isEmpty)
        try n.select(frozen)
        XCTAssertEqual(n.matching[0].id, frozen.id)
        XCTAssertEqual(try n.book.accountCount, 2)
        XCTAssertEqual(try n.book.monthTotals.last, 40200)
        XCTAssertEqual(n.portfolio.accounts.count, 3)
    }
}
