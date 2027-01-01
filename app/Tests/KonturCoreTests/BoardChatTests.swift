import Foundation
import XCTest

@testable import KonturCore

final class BoardChatTests: XCTestCase {
    let board = BoardDraft.example(english: true, ending: "2026-11")

    func testRemoteRelayRequiresFreshOwnerApprovalAndCannotWriteAfterRevocation() throws {
        let share = AgentShare()
        try share.allowDashboardExample()
        let transport = Transport(share, dashboards: true)
        func call(_ name: String, _ input: Payload = [:]) throws -> Payload {
            let body: Payload = [
                "id": 7, "jsonrpc": "2.0", "method": "tools/call",
                "params": ["name": name, "arguments": input,
                           "_meta": ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
                                     "io.modelcontextprotocol/clientInfo": ["name": "tests", "version": "1"],
                                     "io.modelcontextprotocol/clientCapabilities": Payload()] as Payload] as Payload,
            ]
            let request = try JSONSerialization.data(withJSONObject: body)
            let reply = try XCTUnwrap(transport.respond(request))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: reply) as? Payload)
            return try XCTUnwrap(object["result"] as? Payload)
        }
        let original = try XCTUnwrap(share.grant?.id)
        let report = try share.boardCall(BoardTools.progress, args: ["id": board.id], id: original)
        let before = try XCTUnwrap(report["dashboard"] as? Payload)
        var edit = try XCTUnwrap(before["edit"] as? Payload)
        edit["title"] = "Example edit"
        transport.confirmCall = { _, _, _ in false }
        for reply in try [call(BoardTools.publish, edit), call(BoardTools.summary), call("spending_clusters")] {
            XCTAssertEqual(reply["isError"] as? Bool, true)
            XCTAssertNil(reply["structuredContent"])
        }
        let after = try share.boardCall(BoardTools.progress, args: ["id": board.id], id: original)
        XCTAssertEqual((after["dashboard"] as? Payload)?["revision"] as? String, before["revision"] as? String)
        transport.confirmCall = { id, name, draft in
            id == original && name == BoardTools.publish && draft?.draft.title == "Example edit"
        }
        XCTAssertEqual(try call(BoardTools.publish, edit)["isError"] as? Bool, false)
        transport.confirmCall = { _, _, _ in share.revoke(); return true }
        XCTAssertEqual(try call(BoardTools.summary)["isError"] as? Bool, true)
        XCTAssertNil(share.grant)
    }

    func testPromptOmitsNamesAndAllIncomeByDefault() throws {
        let rows = """
        id,date,amount,currency,merchant,category,kind
        salary-test,2026-10-12,8723.21,EUR,Private Sample Name,other,income
        coffee-test,2026-10-13,-15.99,EUR,Coffee Mock,coffee,purchase
        """
        let notebook = Notebook(try Importer.parse(Data(rows.utf8)))
        let line = try BoardChat.prompt(notebook, topic: .opportunities, english: true)
        XCTAssertTrue(line.contains("owner_selected"))
        XCTAssertTrue(line.contains(#""spending_minor":1599"#))
        for forbidden in ["salary-test", "coffee-test", "Private Sample", "Coffee Mock", "872321", "income_minor",
                          "margin_minor", "2026-10-12", notebook.portfolio.accounts[0].id.uuidString] {
            XCTAssertFalse(line.localizedCaseInsensitiveContains(forbidden))
        }
        let withIncome = try BoardChat.prompt(notebook, topic: .changes, english: false, income: true)
        XCTAssertTrue(withIncome.contains("Antworte auf Deutsch."))
        XCTAssertTrue(withIncome.contains(#""income_minor":872321"#))
        XCTAssertFalse(withIncome.contains("Private Sample"))
    }

    func testGoalReviewSharesOnlySelectedMetricsAndRevisionIfRequested() throws {
        var notebook = Notebook(.agentExample)
        let saved = try notebook.publish(.init(board))
        let limited = try BoardChat.prompt(notebook, topic: .review, english: true, board: saved)
        for omit in ["income_minor", "margin_minor", "75000", saved.id, saved.revision, board.title,
                     "Try a monthly limit", "dinner", "cooking"] { XCTAssertFalse(limited.contains(omit)) }
        XCTAssertTrue(limited.contains("fictional_demo"))
        XCTAssertTrue(limited.contains("prior_goals"))
        XCTAssertTrue(limited.contains("pending"))
        XCTAssertTrue(limited.contains(#""headroom_minor":-6340"#))
        XCTAssertThrowsError(try BoardChat.prompt(notebook, topic: .review, english: true, board: saved, revise: true))
        let full = try BoardChat.prompt(notebook, topic: .review, english: false, income: true, board: saved, revise: true)
        for included in [saved.id, saved.revision, "income_minor", "75000"] { XCTAssertTrue(full.contains(included)) }
        XCTAssertFalse(full.contains(board.title))
        XCTAssertThrowsError(try BoardChat.prompt(notebook, topic: .opportunities, english: true, board: saved, revise: true))
        try notebook.removeBoard(saved)
        XCTAssertThrowsError(try BoardChat.prompt(notebook, topic: .review, english: true, board: saved))
    }

    func testPastingOneFencedReplyAndUpdatingWithUndo() throws {
        let request = BoardRequest(board)
        let body = String(decoding: try request.encoded(), as: UTF8.self)
        let reply = try BoardRequest.fromChat(" \n ```json\r\n" + body + "\r\n```\n")
        XCTAssertEqual(reply, request)
        XCTAssertEqual(try BoardRequest.fromChat("```\n" + body + "\n```"), request)
        XCTAssertEqual(try BoardRequest.fromChat(body), request)
        let book = Notebook(.agentExample)
        let saved = try BoardChange.save(reply).applying(to: book)
        let item = try XCTUnwrap(saved.boards.first)
        let other = BoardRequest(.example(english: false, ending: "2026-11"), expected: item.revision)
        let changed = try BoardChange.save(other).applying(to: saved)
        let restored = try BoardChange.undo(XCTUnwrap(changed.boards.first)).applying(to: changed)
        XCTAssertEqual(restored.boards.first?.draft, board)
        let empty = try BoardChange.remove(XCTUnwrap(restored.boards.first)).applying(to: restored)
        XCTAssertTrue(empty.boards.isEmpty)
        XCTAssertEqual(try empty.book.rows, try book.book.rows)
        for broken in ["prefix " + body, body + " extra", "```json", "```\n```", "```json\n" + body,
                       "```html\n" + body + "\n```", body + "\n" + body, String(repeating: " ", count: 21000) + body] {
            XCTAssertThrowsError(try BoardRequest.fromChat(broken))
        }
    }

    func testTransferOnlySecondAccountCannotManufactureSuccess() throws {
        let one = UUID().uuidString + ":item"
        let two = UUID().uuidString + ":item"
        let entries = [
            Entry(id: one, date: "2026-11-02", amount: -300, merchant: "Example", category: .takeaway, kind: .purchase),
            Entry(id: two, date: "2026-11-02", amount: 15000, merchant: "Transfer", category: .other, kind: .transfer),
        ]
        var book = Book(origin: .csv, currency: "EUR", rows: entries, duplicates: 0, lastMonth: "2026-11")
        book.observedAccounts = [0, 0, 0, 0, 0, 2]
        book.accountCount = 2
        let actual = BoardFacts(book, closedThrough: "2026-11").evaluate(board.blocks[1]).last
        XCTAssertEqual(actual?.status, .partial)
        XCTAssertNil(actual?.difference)
        XCTAssertEqual(actual?.actual, 300)
    }
}
