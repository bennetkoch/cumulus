import Foundation
import XCTest

@testable import KonturCore

final class DashboardContinuityTests: XCTestCase {
    let draft = BoardDraft.example(english: true, ending: "2026-11")

    func row(_ id: String, _ amount: Int, _ kind: Movement = .purchase, month: String = "2026-11") -> Entry {
        Entry(id: "s-" + id, date: month + "-08", amount: amount,
              merchant: "Test", category: .takeaway, kind: kind, resolvable: kind != .pending)
    }
    func sheet(_ rows: [Entry], stamp: String = "local-fixture",
               end: String = "2026-10", currency: String = "EUR") -> CumulusDocument {
        CumulusDocument(Notebook(
            Book(origin: .workspace, currency: currency, rows: rows, duplicates: 0, lastMonth: end),
            binding: Importer.digest([stamp])))
    }

    func testLiveMonthIsProvisionalDoesNotWidenLegacyWindow() throws {
        let data = sheet([row("last", -3500, month: "2026-10"), row("today", -1234),
                          row("future", -32000, month: "2026-12")])
        let old = try data.notebook.book
        let live = old.reportingWindow(closedThrough: "2026-10")
        XCTAssertEqual(live.lastMonth, "2026-11")
        XCTAssertEqual(old.lastMonth, "2026-10")
        XCTAssertEqual(Rollup(old).months.last, "2026-10")
        XCTAssertEqual(live.months.count, 6)
        XCTAssertEqual(live.observedAccounts?.suffix(2), [1, 1])
        let facts = BoardFacts(old, closedThrough: "2026-10")
        XCTAssertEqual(facts.months.last?.spending, 1234)
        XCTAssertEqual(facts.evaluate(draft.blocks[1]).last?.status, .pending)
        XCTAssertNil(facts.evaluate(draft.blocks[1]).last?.difference)
        let next = BoardFacts(old, closedThrough: "2026-11").evaluate(draft.blocks[1])
        XCTAssertEqual(next.dropLast().last?.month, "2026-11")
        XCTAssertEqual(next.dropLast().last?.status, .met)
        XCTAssertEqual(next.dropLast().last?.difference, 13766)
        XCTAssertEqual(next.last?.month, "2026-12")
        XCTAssertEqual(next.last?.status, .pending)
        XCTAssertNil(next.last?.difference)
        let demo = Book.demo(ending: "2026-10")
        XCTAssertEqual(demo.reportingWindow(closedThrough: "2026-12").lastMonth, demo.lastMonth)
    }

    func testDashboardPeriodNeedsExplicitReviewWithoutWideningLegacyRead() throws {
        let open = Book.shift(Book.previousMonth, 1)
        let doc = sheet([row("now", -2150, month: open)], end: Book.previousMonth)
        let book = try doc.notebook.book
        let roll = Rollup(book)
        let access = try BoardAccess(notebook: doc.notebook)
        let reviewed = access.facts.months.map(\.month)
        let share = AgentShare()
        XCTAssertEqual(roll.months.last, Book.previousMonth)
        XCTAssertEqual(reviewed.last, open)
        for period: [String]? in [nil, roll.months, Array(reviewed.dropFirst())] {
            _ = share.authorize(roll, goal: doc.notebook.goal, progress: nil, through: nil,
                                tools: [BoardTools.summary], whileCurrent: nil, boards: access,
                                reviewedBoardMonths: period)
            XCTAssertNil(share.grant)
        }
        let id = share.authorize(roll, goal: doc.notebook.goal, progress: nil, through: nil,
                                 tools: [BoardTools.summary], whileCurrent: nil, boards: access,
                                 reviewedBoardMonths: reviewed)
        XCTAssertEqual(share.grant?.id, id)
        XCTAssertEqual(share.grant?.data.months, roll.months)
        XCTAssertEqual(share.grant?.allowedTools, [BoardTools.summary])
    }

    func testLiveWindowKeepsPerAccountCoverage() throws {
        var data = sheet([row("a", -20000)])
        let other = sheet([row("b", 3000, .transfer)])
        let second = try XCTUnwrap(other.notebook.portfolio.accounts.first)
        let next = try data.notebook.portfolio.add(second.book, name: "Other", binding: Importer.digest(["two"]))
        let facts = BoardFacts(try data.notebook.book, closedThrough: "2026-10")
        XCTAssertEqual(facts.months.last?.observed, 1)
        XCTAssertEqual(facts.evaluate(draft.blocks[1]).last?.status, .partial)
        try data.notebook.select("EUR", account: next)
        XCTAssertEqual(BoardFacts(try data.notebook.book, closedThrough: "2026-10")
            .evaluate(draft.blocks[1]).last?.status, .missing)
    }

    func testReportUpdatePreservesChoicesAndBoardHistory() throws {
        let first = row("posted", -1200)
        var data = sheet([first, row("open", -1000, .pending)])
        let account = try XCTUnwrap(data.notebook.portfolio.accounts.first?.id)
        try data.notebook.portfolio.rename(account, "Daily")
        data.note = "Local annotation"
        try data.addEntry(account: account, day: "2026-09-10", name: "Cash", amount: -50, kind: .purchase, category: .takeaway)
        let old = try data.notebook.publish(BoardRequest(draft))
        let edit = BoardDraft.example(english: false, ending: "2026-11")
        let current = try data.notebook.publish(BoardRequest(edit, expected: old.revision))
        let original = try data.exportJSON()
        let next = sheet([first, row("open", -1000), row("new", -14000)])
        let result = try data.mergingOwnerSnapshot(next)
        XCTAssertEqual(result.changes.added, 1)
        XCTAssertEqual(result.changes.settled, 1)
        XCTAssertEqual(try data.exportJSON(), original)
        let copy = result.document
        XCTAssertEqual(copy.note, data.note)
        XCTAssertEqual(copy.notebook.portfolio.accounts.first?.label, "Daily")
        XCTAssertEqual(copy.notebook.portfolio.accounts.first?.id, account)
        XCTAssertEqual(copy.notebook.boards, [current])
        XCTAssertEqual(copy.notebook.boards.first?.previous?.revision, old.current.revision)
        XCTAssertEqual(copy.notebook.portfolio.count, 4)
        XCTAssertEqual(BoardFacts(try copy.notebook.book, closedThrough: "2026-11")
            .evaluate(edit.blocks[1]).last?.status, .missed)
        let retry = try copy.mergingOwnerSnapshot(next)
        XCTAssertTrue(retry.changes.isEmpty)
        XCTAssertEqual(try retry.document.exportJSON(), try copy.exportJSON())
    }

    func testReportUpdateRefusesDifferentProfileAccountAndEvidence() throws {
        let first = row("posted", -1200)
        var data = sheet([first])
        let account = try XCTUnwrap(data.notebook.portfolio.accounts.first?.id)
        try data.addEntry(account: account, day: "2026-10-08", name: "Cash", amount: -50, kind: .purchase, category: .takeaway)
        try data.notebook.publish(BoardRequest(draft))
        let original = try data.exportJSON()
        let mismatch = [
            sheet([first], stamp: "unrelated-profile"),
            sheet([first], currency: "USD"),
            sheet([first], end: "2026-09"),
            sheet([row("replacement", -1200)]),
            sheet([row("posted", -1201)]),
            sheet([row("posted", -1200, .pending)]),
            sheet([first, row("another", -50, month: "2026-10")]),
        ]
        for other in mismatch {
            XCTAssertThrowsError(try data.mergingOwnerSnapshot(other))
            XCTAssertEqual(try data.exportJSON(), original)
        }
    }
}
