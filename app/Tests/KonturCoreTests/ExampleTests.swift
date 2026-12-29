import XCTest

@testable import KonturCore

final class ExampleTests: XCTestCase {
    func testSameHouseholdThreeInputFormats() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        func load(_ example: String) throws -> Data {
            try Data(contentsOf: root.appendingPathComponent("examples/" + example))
        }
        let csv = try Importer.parse(load("normalize.csv"), through: "2025-06")
        let json = try Importer.parse(load("enable-page.json"), through: "2025-06")
        let sheet = try BankSheet(detect: load("bank.csv"))
        let bank = try sheet.book(sheet.guess, through: "2025-06")
        let baseline = Rollup(csv)
        for book in [csv, bank, json] {
            let d = Rollup(book)
            XCTAssertEqual(d.categories, baseline.categories)
            XCTAssertEqual(d.plan(Goal(target: 5000)), baseline.plan(Goal(target: 5000)))
            XCTAssertEqual(d.counts.reduce(0, +), 114)
            XCTAssertEqual(d.repeats.first?.change, 200)
            XCTAssertEqual(d.trial(Habit(category: .takeaway, keep: 3, replacement: 600), for: Goal())?.average, 5133)
        }
    }
}
