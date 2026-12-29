import XCTest

@testable import KonturCore

final class ImportTests: XCTestCase {
    let header = "id;date;amount;currency;merchant;kind;category\n"
    func parse(_ s: String) throws -> Book { try Importer.parse(Data(s.utf8), through: "2025-03") }
    func invalid(_ s: String, _ expected: ImportFailure) {
        XCTAssertThrowsError(try parse(s)) { XCTAssertEqual($0 as? ImportFailure, expected) }
    }
    func testNormalizedCSV() throws {
        let csv =
            "\u{feff}" + header
            + "a;2024-02-29;-4,20;EUR;\"Lumi; \"\"Coffee\"\"\";;\r\nb;2024-03-01;1,03;EUR;Café;refund;coffee\r\n"
        let d = try parse(csv)
        XCTAssertEqual(d.rows.first?.merchant, "Lumi; \"Coffee\"")
        XCTAssertEqual(d.rows.map(\.category), [.coffee, .coffee])
        XCTAssertEqual(d.expenses.map(\.expense), [420, -103])
        XCTAssertEqual(d.lastMonth, "2024-03")
    }
    func testPendingAndDedup() throws {
        let final = "x;2025-03-04;-17;EUR;Bistro;purchase;\n"
        let temp = "x;2025-03-03;-19;EUR;Bistro;pending;\n"
        for body in [temp + final + final, final + temp + final] {
            let d = try parse(header + body)
            XCTAssertEqual(d.rows.count, 1)
            XCTAssertEqual(d.duplicates, 2)
            XCTAssertEqual(d.expenses.first?.expense, 1700)
        }
        invalid(header + final + "x;2025-03-04;-18;EUR;Bistro;purchase;", .conflict)
        let ambiguous = ";2025-03-04;-8;EUR;Bistro;purchase;\n"
        let d = try parse(header + final + ambiguous + ambiguous)
        XCTAssertEqual(d.review, 2)
        XCTAssertEqual(d.expenses.count, 1)
    }
    func testMalformedAndUnclear() throws {
        let line = "a;2025-03-04;-1;EUR;Bistro;purchase;\n"
        invalid(header + "a;2025-02-29;-1;EUR;Bistro;purchase;", .date)
        invalid(header + "a;2024-02-29;1;EUR;Bistro;purchase;", .amount)
        invalid(header + line + "b;2025-03-04;-1;USD;Bistro;purchase;", .currency)
        invalid(header + "a;2024-02-29;-1;JPY;Bistro;purchase;", .currency)
        invalid(header + "a;2024-02-29;-1;EUR;\"broken;purchase;", .format)
        invalid(header + "a;2024-02-29;-1;EUR;\u{202E}Bistro;purchase;", .fields)
        invalid(header + "a;2025-04-04;-1;EUR;Bistro;purchase;", .empty)
        for bad in ["1.000", "1,111.00", "-2,30,00", "NaN", "9e5", "--1", "+ 45", "1.", "1 2", "-99999999999"] {
            invalid(header + "x;2025-03-04;" + bad + ";EUR;Bistro;purchase;", .amount)
        }
        let d = try parse(header + line + "b;2025-03-04;1;EUR;Cafe;;\nc;2025-03-04;-999;EUR;Unknown transfer;;")
        XCTAssertEqual(d.review, 2)
    }
    func testBankingPageRequiresDirectionAndFinality() throws {
        func txn(_ id: String, _ dir: String = "DBIT", _ status: String = "BOOK", _ value: String = "12.24")
            -> Payload
        {
            [
                "entry_reference": id, "credit_debit_indicator": dir, "status": status, "booking_date": "2025-03-01",
                "creditor": ["name": "Café"],
                "transaction_amount": ["currency": "EUR", "amount": value],
            ]
        }
        func page(_ t: [Payload], next: Any = NSNull()) throws -> Book {
            let data = try JSONSerialization.data(withJSONObject: ["transactions": t, "continuation_key": next])
            return try Importer.parse(data, through: "2025-03")
        }
        let d = try page([
            txn("a"), txn("b", "CRDT"), txn("c", "?"), txn("d", "DBIT", "PDNG"), txn("NOTPROVIDED"),
            txn("e", "DBIT", "OTHER"),
        ])
        XCTAssertEqual(d.expenses.count, 1)
        XCTAssertEqual(d.expenses[0].amount, -1224)
        XCTAssertEqual(d.review, 4)
        XCTAssertEqual(d.pending, 1)
        XCTAssertThrowsError(try page([txn("a")], next: "page2")) {
            XCTAssertEqual($0 as? ImportFailure, .pagination)
        }
        XCTAssertThrowsError(try page([txn("a", "DBIT", "BOOK", "-9.00")])) {
            XCTAssertEqual($0 as? ImportFailure, .amount)
        }
    }
}
