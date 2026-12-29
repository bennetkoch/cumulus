import XCTest

@testable import KonturCore

final class BankSheetTests: XCTestCase {
    let csv = """
        Kontoumsätze
        Stand;01.10.2025
        "Buchungsdatum";"Zahlungsempfänger*in";"Buchungstext";"Betrag (€)";"Status"
        23.08.2025;Café;Kartenzahlung;-1.234,56;Gebucht
        23.08.2025;Café;Umbuchung;-900,00;Gebucht
        23.08.2025;Café;Kartenzahlung;-48,00;Vorgemerkt
        23.08.2025;Café;Kartenzahlung;-50,00;Storniert
        23.08.2025;Café;Erstattung;19,80;Gebucht
        """
    func testFirstRowAndMissingUnit() throws {
        let sheet = try BankSheet(detect: Data(csv.utf8))
        var map = sheet.guess
        XCTAssertFalse(map.ready)
        XCTAssertEqual(sheet.sample(map.merchant), "Café")
        map.unit = "EUR"
        XCTAssertTrue(map.ready)
        let book = try sheet.book(map, through: "2025-08")
        XCTAssertEqual(book.monthTotals.last, 121476)
        XCTAssertEqual(book.pending, 1)
        XCTAssertEqual(book.review, 1)
        XCTAssertEqual(book.expenses.count, 2)
        map.date = map.amount
        XCTAssertFalse(map.ready)
        XCTAssertThrowsError(try sheet.book(map))
    }
    func testEnglishBank() throws {
        let rows = """
            Type,Completed Date,Description,Amount,Currency,State,Transaction ID
            Card Payment,2025-01-06 11:12:18,Restaurant,"-1,125.40",GBP,Completed,a
            Transfer,2025-01-10,Restaurant,-420.10,GBP,Completed,b
            Card Payment,2025-01-10,Restaurant,-44.10,GBP,REVERTED,c
            """
        let sheet = try BankSheet(detect: Data(rows.utf8))
        XCTAssertTrue(sheet.guess.ready)
        let book = try sheet.book(sheet.guess, through: "2025-02")
        XCTAssertEqual(book.expenses.count, 1)
        XCTAssertEqual(book.review, 2)
        XCTAssertEqual(book.rows.first(where: { $0.amount == -42010 })?.kind, .review)
        XCTAssertEqual(book.monthTotals.last, 112540)
        XCTAssertEqual(book.currency, "GBP")
    }
    func testNoHeuristicRepairOfKnownFormats() {
        for text in [
            "date,amount,merchant,currency,kind\n2025-01-01,-2,Cafe,EUR,bad", "date;amount;merchant\n2025-01-10;2",
            "{\"transactions\":[]}",
        ] {
            XCTAssertThrowsError(try BankSheet(detect: Data(text.utf8)))
        }
        XCTAssertThrowsError(try BankSheet.bankAmount("1.230"))
        XCTAssertThrowsError(try BankSheet.bankDate("07/05/2025"))
    }
}
