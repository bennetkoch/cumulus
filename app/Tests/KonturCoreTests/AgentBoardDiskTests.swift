#if os(macOS)
    import CryptoKit
    import Foundation
    import XCTest

    @testable import KonturCore

    final class AgentBoardDiskTests: XCTestCase, @unchecked Sendable {
        private func message(_ name: String, _ arguments: Payload, _ pipe: Transport) throws -> Payload {
            let input: Payload = [
                "jsonrpc": "2.0", "id": 5, "method": "tools/call",
                "params": ["name": name, "arguments": arguments] as Payload,
            ]
            let bytes = try JSONSerialization.data(withJSONObject: input)
            let response = try XCTUnwrap(pipe.respond(bytes))
            let value = try XCTUnwrap(try JSONSerialization.jsonObject(with: response) as? Payload)
            return try XCTUnwrap(value["result"] as? Payload)
        }

        @MainActor func testPersonalSessionAllowsOnlyExplicitBoardWritesAndRefreshesTheUnlockedApp() async throws {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let key = SymmetricKey(size: .bits256)
            let disk = CumulusDevice(directory: root, key: { _ in key }, eraseKey: {})
            let other = CumulusDevice(directory: root, key: { _ in key }, eraseKey: {})
            let model = CumulusController(disk: other, authorize: {})
            await model.prepare()
            var doc = try CumulusDocument.empty(name: "DoNotDiscloseAccount")
            doc.note = "DoNotDiscloseNote"
            let id = try XCTUnwrap(doc.notebook.portfolio.accounts.first?.id)
            try doc.addEntry(account: id, day: Book.previousMonth + "-06", name: "DoNotDiscloseMerchant",
                             amount: -3200, kind: .purchase, category: .takeaway)
            let saved = await model.replace(with: doc)
            XCTAssertTrue(saved)
            let firstVersion = try XCTUnwrap(model.version)
            let share = AgentShare()
            let otherShare = AgentShare()
            let pipe = Transport(share, dashboards: true)
            let initRequest = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#
            _ = pipe.respond(Data(initRequest.utf8))
            let example = BoardDraft.example(english: true, ending: Book.previousMonth)
            let args = try XCTUnwrap(JSONSerialization.jsonObject(with: BoardRequest(example).encoded()) as? Payload)
            XCTAssertTrue(try message(BoardTools.publish, args, pipe)["isError"] as? Bool == true)
            let p = try await disk.projection()
            XCTAssertThrowsError(try p.allow(share, tools: [BoardTools.publish], minutes: 5))
            try p.allow(share, tools: Coach.toolNames, minutes: 5)
            XCTAssertTrue(try message(BoardTools.publish, args, pipe)["isError"] as? Bool == true)
            XCTAssertTrue(try message(BoardTools.summary, [:], pipe)["isError"] as? Bool == true)
            let prior = try await disk.load()
            XCTAssertEqual(prior?.id, firstVersion)
            try p.allow(share, tools: BoardTools.names, minutes: 5)
            let concurrent = try await other.projection()
            try concurrent.allow(otherShare, tools: BoardTools.names, minutes: 5)
            let summary = try message(BoardTools.summary, [:], pipe)
            XCTAssertFalse(String(describing: summary).contains("DoNotDisclose"))
            XCTAssertFalse(String(describing: summary).contains(id.uuidString))
            let written = try message(BoardTools.publish, args, pipe)
            let response = try XCTUnwrap(written["structuredContent"] as? Payload)
            XCTAssertEqual(response["status"] as? String, "saved_on_mac")
            let revision = try XCTUnwrap(response["revision"] as? String)
            let loaded = try await other.load()
            XCTAssertEqual(loaded?.data.document?.notebook.boards.first?.revision, revision)
            XCTAssertEqual(loaded?.data.document?.note, "DoNotDiscloseNote")
            XCTAssertEqual(try loaded?.data.document?.notebook.book.rows.first?.amount, -3200)
            XCTAssertNotEqual(loaded?.id, firstVersion)
            XCTAssertNil(otherShare.grant)
            XCTAssertFalse(p.ready)
            XCTAssertNotNil(share.grant)
            await model.refreshAgentBoards()
            XCTAssertEqual(model.version, loaded?.id)
            let result = try message(BoardTools.progress, ["id": example.id], pipe)
            XCTAssertFalse(String(describing: result).contains("DoNotDisclose"))
            XCTAssertTrue(String(describing: result).contains("3200"))
            var update = args
            update["if_revision"] = revision
            update["title"] = "Read the follow-up next week"
            XCTAssertFalse(try message(BoardTools.publish, update, pipe)["isError"] as? Bool == true)
            let once = try await disk.load()
            XCTAssertEqual(once?.data.document?.notebook.boards.first?.previous?.draft, example)
            XCTAssertEqual(once?.data.document?.notebook.boards.first?.draft.title, update["title"] as? String)
            let stored = try Data(contentsOf: root.appendingPathComponent("personal.cmdevice"))
            XCTAssertNil(stored.range(of: Data("Read the follow-up next week".utf8)))
            _ = try message(BoardTools.publish, update, pipe)
            let again = try await disk.load()
            XCTAssertEqual(once?.id, again?.id)
            await model.refreshAgentBoards()
            XCTAssertEqual(model.version, once?.id)
            var changed = try XCTUnwrap(model.document)
            changed.note = "Owner change"
            let ok = await model.replace(with: changed)
            XCTAssertTrue(ok)
            XCTAssertNil(share.grant)
            XCTAssertEqual(try message(BoardTools.publish, args, pipe)["isError"] as? Bool, true)
            let after = try await other.load()
            XCTAssertEqual(after?.data.document?.note, "Owner change")
            XCTAssertEqual(after?.id, model.version)
        }
    }
#endif
