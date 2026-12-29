import XCTest

@testable import KonturCore

final class HandoffTests: XCTestCase {
    private let input: [String: Any] = [
        "version": 1, "expectedAccounts": 2, "expectedRows": 6, "expectedLinked": 1, "consents": 1, "warnings": 2,
        "stamp": "2026-10-15T10:05:00Z", "observed": "2026-10-15",
        "accounts": [
            ["alias": "everyday", "unit": "EUR", "linked": true],
            ["alias": "reserve", "unit": "USD", "linked": false],
        ],
        "periods": [
            [
                "month": "2026-10", "unit": "EUR", "income": 400, "booked": 4, "spending": 800,
                "categories": ["Food": 800],
            ]
        ],
    ]
    private var rows: [[String: Any]] {
        var xs: [[String: Any]] = []
        for (i, item) in [
            ("purchase", -900, "booked"), ("refund", 100, "booked"), ("income", 400, "booked"),
            ("transfer", -7000, "booked"),
            ("purchase", -5000, "pending"), ("purchase", 900, "review"),
        ].enumerated() {
            xs.append([
                "amount": item.1, "date": "2026-10-10", "key": String(repeating: String(i), count: 64),
                "kind": item.0, "status": item.2, "category": "Food", "unit": "EUR", "account": "everyday",
            ])
        }
        return xs
    }
    func parse(_ edits: [String: Any] = [:], first: [String: Any] = [:]) throws -> Handoff {
        var obj = input
        var batch = rows
        batch[0].merge(first) { _, new in new }
        obj["rows"] = batch
        obj.merge(edits) { _, new in new }
        return try Handoff(JSONSerialization.data(withJSONObject: obj))
    }
    func testNoInferredCashOrDuplicateSpending() throws {
        let value = try parse()
        XCTAssertEqual(value.summary.withActivity, 1)
        XCTAssertEqual(value.accounts[1].count, 0)
        XCTAssertEqual(value.summary.currencies, 2)
        XCTAssertEqual(value.summary.booked, 4)
        XCTAssertEqual(value.summary.review, 1)
        XCTAssertEqual(value.summary.pending, 1)
        XCTAssertEqual(value.periods.first?.spending, 800)
        let publicResult = String(decoding: try JSONEncoder().encode(value.summary), as: UTF8.self)
        for forbidden in ["everyday", "Food", "2026", "800", "USD"] {
            XCTAssertFalse(publicResult.contains(forbidden))
        }
    }
    func testExperimentOnlyUsesBookedPurchasesAndDoesNotInventAnAverage() throws {
        var lines = rows
        for i in 0..<3 {
            var line = lines[0]
            line["amount"] = -(i + 2) * 100
            line["key"] = String(repeating: String(i + 6), count: 64)
            lines.append(line)
        }
        let report = try parse([
            "rows": lines, "expectedRows": 9,
            "periods": [
                [
                    "month": "2026-10", "unit": "EUR", "income": 400, "booked": 7, "spending": 1700,
                    "categories": ["Food": 1700],
                ]
            ],
        ])
        let test = try XCTUnwrap(report.experiments.first)
        XCTAssertEqual(report.experiments.count, 1)
        XCTAssertEqual(test.purchases, 4)
        XCTAssertEqual(test.net, 1700)
        XCTAssertEqual(test.gross, 1800)
        XCTAssertEqual(test.effect(replacing: 2, costEach: 100), 200...1100)
        XCTAssertEqual(test.effect(replacing: 2, costEach: 800), (-1200)...(-300))
        XCTAssertNil(test.effect(replacing: 3, costEach: 0))
        XCTAssertNil(test.effect(replacing: 1, costEach: 0))
        XCTAssertNil(test.effect(replacing: 2, costEach: Int.max))
        XCTAssertTrue(try parse().experiments.isEmpty)
        let encoded = String(decoding: try JSONEncoder().encode(report.summary), as: UTF8.self)
        XCTAssertFalse(encoded.contains("Food"))
    }
    func testIntegrity() throws {
        for patch: [String: Any] in [
            ["status": "pending"], ["key": String(repeating: "1", count: 64)], ["date": "2026-10-16"],
            ["unit": "USD"], ["amount": -901], ["amount": 900], ["kind": "refund"], ["category": "Drinks"],
            ["account": "other"],
            ["amount": Int.min], ["category": "F\u{202e}ood"],
        ] {
            XCTAssertThrowsError(try parse(first: patch))
        }
        for patch: [String: Any] in [
            ["expectedLinked": 2], ["consents": 2], ["periods": []], ["expectedRows": 900],
            ["rows": rows.dropLast().map { $0 }], ["stamp": "bad"],
        ] {
            XCTAssertThrowsError(try parse(patch))
        }
        XCTAssertThrowsError(try Handoff(Data(repeating: 0, count: Handoff.limit + 1)))
    }
}
