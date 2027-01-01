import Foundation
import XCTest

@testable import KonturCore

final class AgentBoardTests: XCTestCase {
    let a = BoardDraft.example(english: true, ending: "2026-11")
    let b = BoardDraft.example(english: false, ending: "2026-11")

    func testOneDecoderForPasteAndTransport() throws {
        let request = BoardRequest(a)
        let bytes = try request.encoded()
        XCTAssertEqual(try BoardRequest(data: bytes), request)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? Payload)
        for key in ["path", "account", "token", "metadata", "workspace", "sync", "action", "revision"] {
            var changed = object
            changed[key] = "not accepted"
            XCTAssertThrowsError(try BoardRequest(arguments: changed))
        }
        let invalid: [Payload] = [
            [:], ["kind": "note", "text": "  "], ["kind": "action", "text": "ok\u{202e}"],
            ["kind": "action", "text": String(repeating: "a", count: 421)],
            ["kind": "script", "code": "ignored"], ["kind": "note", "text": "ok", "url": "unavailable"],
            ["kind": "trend", "measure": "income", "category": "shopping"],
            ["kind": "budget", "amount_minor": true, "start_month": "2026-01"],
            ["kind": "budget", "amount_minor": 0.1, "start_month": "2026-01"],
            ["kind": "budget", "amount_minor": -1, "start_month": "2026-01"],
            ["kind": "savings", "amount_minor": 0, "start_month": "2026-01"],
            ["kind": "savings", "amount_minor": 5, "start_month": "2026-13"],
            ["kind": "savings", "amount_minor": 5, "start_month": "2026-04", "category": "sport"],
            ["kind": "metric", "measure": "spending", "actual_minor": 0],
            ["kind": "breakdown", "category": NSNull()], ["kind": "metric", "measure": "balance"],
        ]
        for item in invalid {
            object["blocks"] = [item]
            XCTAssertThrowsError(try BoardRequest(arguments: object))
        }
        object["blocks"] = Array(repeating: ["kind": "breakdown"], count: 13)
        XCTAssertThrowsError(try BoardRequest(arguments: object))
        object["blocks"] = [Payload](repeating: ["kind": "budget", "amount_minor": 50, "start_month": "2026-05"], count: 2)
        XCTAssertThrowsError(try BoardRequest(arguments: object))
        object["blocks"] = [["kind": "breakdown"]]
        for id in ["A", "mix.ed", "", "-", "-a", "a-", "a/b", "foo\n", String(repeating: "a", count: 41)] {
            object["id"] = id
            XCTAssertThrowsError(try BoardRequest(arguments: object))
        }
        XCTAssertThrowsError(try BoardRequest(data: Data(count: 20_481)))
    }

    func testVersionedBoardsAndOwnerUndoDoNotModifyTheLedger() throws {
        var doc = try CumulusDocument.empty()
        let oldData = try doc.exportJSON()
        let oldBook = try doc.notebook.book
        XCTAssertEqual(doc.format, 1)
        let first = try doc.notebook.publish(BoardRequest(a))
        XCTAssertEqual(try doc.notebook.publish(BoardRequest(a)), first)
        XCTAssertEqual(doc.format, 2)
        XCTAssertNil(first.previous)
        XCTAssertThrowsError(try doc.notebook.publish(BoardRequest(b)))
        let next = try doc.notebook.publish(BoardRequest(b, expected: first.revision))
        XCTAssertEqual(next.previous, first.current)
        XCTAssertThrowsError(try doc.notebook.undoBoard(first))
        XCTAssertThrowsError(try doc.notebook.removeBoard(first))
        let key = RecoveryKey()
        let copy = try key.open(key.archive(doc))
        XCTAssertEqual(copy.notebook.boards.map(\.revision), [next.revision])
        XCTAssertEqual(copy.notebook.boards.first?.previous?.draft, a)
        XCTAssertEqual(copy.format, 2)
        XCTAssertEqual(try copy.notebook.book.rows.map(\.amount), oldBook.rows.map(\.amount))
        var bad = try XCTUnwrap(JSONSerialization.jsonObject(with: doc.exportJSON()) as? Payload)
        bad["format"] = 1
        XCTAssertThrowsError(try CumulusDocument.restoreJSON(JSONSerialization.data(withJSONObject: bad)))
        try doc.notebook.undoBoard(next)
        let restored = try XCTUnwrap(doc.notebook.boards.first)
        XCTAssertEqual(restored.draft, a)
        XCTAssertNotEqual(restored.revision, first.revision)
        XCTAssertThrowsError(try doc.notebook.publish(BoardRequest(b, expected: first.revision)))
        try doc.notebook.removeBoard(restored)
        XCTAssertTrue(doc.notebook.boards.isEmpty)
        XCTAssertEqual(doc.format, 1)
        XCTAssertEqual(try doc.exportJSON(), oldData)
    }

    func testExactSelectionProtectionAndLimits() throws {
        var doc = try CumulusDocument.empty()
        let firstID = try XCTUnwrap(doc.notebook.portfolio.accounts.first?.id)
        let first = try doc.notebook.publish(BoardRequest(a))
        try doc.addAccount(name: "Other", currency: "USD")
        try doc.notebook.select("USD")
        XCTAssertTrue(doc.notebook.boards.isEmpty)
        XCTAssertThrowsError(try doc.notebook.removeBoard(first))
        XCTAssertThrowsError(try doc.notebook.publish(BoardRequest(a)))
        try doc.addAccount(name: "Second", currency: "EUR")
        try doc.notebook.select("EUR")
        XCTAssertTrue(doc.notebook.boards.isEmpty)
        _ = try doc.notebook.publish(BoardRequest(a))
        try doc.notebook.select("EUR", account: firstID)
        XCTAssertEqual(doc.notebook.boards.first?.current, first.current)
        doc.notebook.goal = Goal(protect: [.takeaway])
        XCTAssertThrowsError(try doc.notebook.publish(BoardRequest(b, expected: first.revision))) {
            XCTAssertEqual($0 as? BoardError, .protected)
        }
        for n in 0..<10 {
            let item = BoardDraft(id: "test-\(n)", title: "Check", currency: "EUR", blocks: [.init(.breakdown)])
            try doc.notebook.publish(BoardRequest(item))
        }
        let blocked = BoardDraft(id: "too-many", title: "More", currency: "EUR", blocks: [.init(.breakdown)])
        XCTAssertThrowsError(try doc.notebook.publish(BoardRequest(blocked))) {
            XCTAssertEqual($0 as? BoardError, .full)
        }
        _ = try doc.validated()
    }

    func testNoFabricatedGoalSuccessAndExactMinorUnits() throws {
        func row(_ n: Int, _ month: String, _ amount: Int, _ kind: Movement) -> Entry {
            .init(id: "\(n)", date: month + "-04", amount: amount, merchant: "Test", category: .takeaway, kind: kind)
        }
        var book = Book(origin: .csv, currency: "EUR", rows: [
            row(1, "2026-09", 220000, .income), row(2, "2026-09", -33333, .purchase),
            row(3, "2026-09", 4350, .refund), row(4, "2026-09", -36000, .transfer),
            row(5, "2026-10", -9000, .purchase), row(6, "2026-10", -4000, .pending),
            row(7, "2026-11", -15000, .purchase), row(8, "2026-11", 90000, .income),
        ], duplicates: 0, lastMonth: "2026-11")
        let scope = BoardFacts(book, closedThrough: "2026-11")
        let cap = a.blocks[1]
        let actual = scope.evaluate(cap)
        XCTAssertEqual(actual.map(\.status), [.beforeStart, .beforeStart, .beforeStart, .missed, .pending, .met])
        XCTAssertEqual(actual.map(\.actual), [nil, nil, nil, 28983, 9000, 15000])
        XCTAssertEqual(actual.map(\.difference), [nil, nil, nil, -13983, nil, 0])
        let target = scope.evaluate(a.blocks[4])
        XCTAssertEqual(target[3].difference, 116017)
        XCTAssertEqual(target.last?.status, .met)
        let unknown = scope.evaluate(.init(.savings, amount: 1, start: "2026-05"))
        XCTAssertEqual(unknown[1].status, .missing)
        XCTAssertEqual(BoardFacts(book, closedThrough: "2026-10").evaluate(cap).last?.status, .pending)
        book.accountCount = 2
        book.observedAccounts = [0, 0, 0, 1, 2, 1]
        let partial = BoardFacts(book, closedThrough: "2026-11").evaluate(cap)
        XCTAssertEqual(partial[3].status, .partial)
        XCTAssertNil(partial.last?.difference)
    }

    func testDemoGrantCannotBeEscalatedAndDoesNotPersist() throws {
        let share = AgentShare()
        share.allow(Rollup(.agentExample), goal: Goal(), tools: BoardTools.allNames)
        XCTAssertNil(share.grant)
        try share.allowDashboardExample()
        let id = try XCTUnwrap(share.grant?.id)
        let review = try share.boardCall(BoardTools.progress, args: ["id": a.id], id: id)
        let report = try XCTUnwrap(review["dashboard"] as? Payload)
        var changes = try XCTUnwrap(report["edit"] as? Payload)
        changes["title"] = "Example"
        let saved = try share.boardCall(BoardTools.publish, args: changes, id: id)
        XCTAssertEqual(saved["status"] as? String, "saved_for_this_session")
        let retry = try share.boardCall(BoardTools.publish, args: changes, id: id)
        XCTAssertEqual(retry["revision"] as? String, saved["revision"] as? String)
        changes["title"] = "Stale edit"
        XCTAssertThrowsError(try share.boardCall(BoardTools.publish, args: changes, id: id))
        share.revoke()
        XCTAssertThrowsError(try share.boardCall(BoardTools.publish, args: changes, id: id))
        try share.allowDashboardExample()
        let newID = try XCTUnwrap(share.grant?.id)
        XCTAssertNotEqual(id, newID)
        XCTAssertThrowsError(try share.boardCall(BoardTools.progress, args: [:], id: id))
        let fresh = try share.boardCall(BoardTools.progress, args: ["id": a.id], id: newID)
        XCTAssertEqual((fresh["dashboard"] as? Payload)?["title"] as? String, a.title)
    }
}
