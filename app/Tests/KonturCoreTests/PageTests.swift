import XCTest

@testable import KonturCore

private func page(_ id: String, _ next: String?, amount: String = "12.00", currency: String = "EUR") throws -> Data {
    let tx: Payload = [
        "transaction_amount": ["currency": currency, "amount": amount], "booking_date": "2025-05-02",
        "status": "BOOK", "credit_debit_indicator": "DBIT", "entry_reference": id,
        "creditor": ["name": "Café"],
    ]
    return try JSONSerialization.data(
        withJSONObject: ["transactions": [tx], "continuation_key": next.map { $0 as Any } ?? NSNull()] as Payload)
}
final class PageTests: XCTestCase, @unchecked Sendable {
    func testOpaqueCursorsAndOverlap() async throws {
        let first = try page("a", "test+/as-is")
        let next = try page("a", "test=2")
        let last = try page("b", nil)
        let book = try await EnablePages.collect(through: "2025-05") { token in
            switch token {
            case nil: return first
            case "test+/as-is": return next
            case "test=2": return last
            default: throw ImportFailure.format
            }
        }
        XCTAssertEqual(book.inputCount, 3)
        XCTAssertEqual(book.duplicates, 1)
        XCTAssertEqual(book.expenses.count, 2)
        XCTAssertEqual(book.monthTotals.last, 2400)
    }
    func testAllOrNothing() async throws {
        let first = try page("a", "same")
        for issue in [ImportFailure.pagination, .currency, .conflict, .format] {
            do {
                _ = try await EnablePages.collect { token in
                    if token == nil { return first }
                    switch issue {
                    case .pagination: return first
                    case .currency: return try page("b", nil, currency: "USD")
                    case .conflict: return try page("a", nil, amount: "250.00")
                    default: return Data("[]".utf8)
                    }
                }
                XCTFail("Expected rejection")
            } catch { XCTAssertEqual(error as? ImportFailure, issue) }
        }
        do {
            _ = try await EnablePages.collect { token in
                if token == nil { return first }
                throw URLError(.timedOut)
            }
            XCTFail("Unexpected partial result")
        } catch { XCTAssertEqual(error as? ImportFailure, .pagination) }
    }
}
