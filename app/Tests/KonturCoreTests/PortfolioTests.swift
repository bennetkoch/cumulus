import XCTest

@testable import KonturCore

final class PortfolioTests: XCTestCase {
    func parse(_ rows: String) throws -> Book {
        try Importer.parse(Data(("id,date,amount,currency,merchant,kind\n" + rows).utf8), through: "2026-06")
    }
    let first = "k-2001,2026-02-01,-5,EUR,Café,purchase\nx,2026-02-01,-12,EUR,Bus,pending"
    func testOverlapAndRules() throws {
        let book = try parse(first)
        XCTAssertFalse(book.rows[0].id.contains("k-2001"))
        var p = Portfolio(book)
        let id = p.accounts[0].id
        p.assign("cafe", to: .dining, currency: "EUR")
        let next = try parse(first + "\nx,2026-02-02,-9,EUR,Bus,purchase\nz,2026-03-01,-4,EUR,Cafe,purchase")
        try p.merge(next, into: id)
        try p.merge(next, into: id)
        try p.merge(book, into: id)
        let all = try p.book("EUR")
        XCTAssertEqual(all.rows.count, 3)
        XCTAssertEqual(all.expenses.filter { $0.category == .dining }.count, 2)
        XCTAssertEqual(all.pending, 0)
        XCTAssertEqual(all.monthTotals.reduce(0, +), 1800)
        XCTAssertThrowsError(
            try p.merge(parse("a,2026-02-01,-7,EUR,Cafe,purchase\nx,2026-02-02,-7,EUR,Bus,purchase"), into: id))
        XCTAssertEqual(p.count, 3)
        XCTAssertThrowsError(try p.add(book, name: "Copy"))
    }
    func testCurrenciesAndIdentity() throws {
        var p = Portfolio(try parse(first))
        let id = try p.add(parse("k-2001,2026-02-01,-4,EUR,Café,purchase"), name: "Karte")
        let usd = try p.add(parse("k-2001,2026-02-01,-20,USD,Café,purchase"), name: "Dollar")
        XCTAssertEqual(try p.book("EUR").monthTotals.last, 900)
        XCTAssertEqual(try p.book("EUR", account: id).monthTotals.last, 400)
        XCTAssertEqual(try p.book("USD").monthTotals.last, 2000)
        XCTAssertThrowsError(try p.book("EUR", account: usd))
        XCTAssertEqual(Set(try p.book("EUR").rows.map(\.id)).count, 3)
        XCTAssertThrowsError(try p.rename(usd, "Karte"))
        try p.move(usd, by: -1)
        XCTAssertEqual(p.accounts[1].id, usd)
        XCTAssertThrowsError(try p.merge(parse(first), into: usd))
        XCTAssertThrowsError(try p.add(.demo(), name: "Fake"))
    }
    func testMissingAndAmbiguous() throws {
        let six = (1...6).map { "j\($0),2026-0\($0)-09,-100,EUR,Cafe,purchase" }.joined(separator: "\n")
        var p = Portfolio(try parse(six))
        XCTAssertTrue(Rollup(try p.book("EUR")).canCompare)
        let missing = try parse(",2026-02-01,-1,EUR,Cafe,purchase")
        let id = try p.add(missing, name: "Other")
        XCTAssertFalse(Rollup(try p.book("EUR")).canCompare)
        XCTAssertEqual(try p.book("EUR").missingAccountMonths, 5)
        try p.merge(missing, into: id)
        XCTAssertEqual(p.count, 7)
        XCTAssertThrowsError(try p.merge(parse("new,2026-02-01,-1,EUR,Cafe,purchase"), into: id))
    }
    func testPossibleReissuedReferencesAreNotDoubleCounted() throws {
        func set(_ prefix: String, _ through: Int) throws -> Book {
            try parse(
                (1...through).map { "\(prefix)\($0),2026-02-0\($0),-\($0).00,EUR,Bistro,purchase" }.joined(
                    separator: "\n"))
        }
        let first = try set("a", 4)
        let other = try set("b", 3)
        var p = Portfolio(first)
        let id = p.accounts[0].id
        XCTAssertThrowsError(try p.add(other, name: "Repeat"))
        XCTAssertThrowsError(try p.merge(other, into: id))
        XCTAssertEqual(p.count, 4)
        try p.merge(set("a", 5), into: id)
        XCTAssertEqual(p.count, 5)
        // One legitimate second purchase at the same venue on the same day is allowed.
        try p.merge(parse("c1,2026-02-01,-1.00,EUR,Bistro,purchase"), into: id)
        XCTAssertEqual(p.count, 6)
        var linked = Portfolio(first, binding: "A")
        try linked.add(other, name: "Another", binding: "B")
        XCTAssertEqual(linked.accounts.count, 2)
        XCTAssertThrowsError(try linked.add(other, name: "Duplicate", binding: "A"))
    }
    func testOwnerReview() throws {
        let book = try parse(first + "\nz,2026-02-02,3,EUR,Cafe,review")
        var p = Portfolio(book)
        let row = try XCTUnwrap(p.book("EUR").rows.first { $0.kind == .review })
        XCTAssertThrowsError(try p.resolve(row.id, as: .purchase, category: .coffee))
        XCTAssertThrowsError(try p.resolve(p.book("EUR").rows[1].id, as: .purchase, category: .travel))
        try p.resolve(row.id, as: .refund, category: .coffee)
        try p.merge(book, into: p.accounts[0].id)
        XCTAssertEqual(try p.book("EUR").review, 0)
        XCTAssertEqual(try p.book("EUR").monthTotals.last, 200)
        XCTAssertEqual(p.accounts[0].book.review, 1)
    }
}
