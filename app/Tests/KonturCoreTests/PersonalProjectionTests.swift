#if os(macOS)
    import CryptoKit
    import Foundation
    import XCTest
    @testable import KonturCore

    final class PersonalProjectionTests: XCTestCase, @unchecked Sendable {
        func testExplicitProtectedProjectionNeverFollowsNewerSnapshots() async throws {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let key = SymmetricKey(size: .bits256)
            let disk = CumulusDevice(directory: root, key: { _ in key }, eraseKey: {})
            let otherWindow = CumulusDevice(directory: root, key: { _ in key }, eraseKey: {})
            var state = DeviceWorkspace()
            var doc = try CumulusDocument.empty(name: "Synthetic workshop")
            let account = try XCTUnwrap(doc.notebook.portfolio.accounts.first?.id)
            try doc.addEntry(
                account: account, day: Book.previousMonth + "-02", name: "Synthetic Market",
                amount: -2300, kind: .purchase, category: .travel)
            doc.note = "For the local owner only"
            try state.change(doc)
            let old = try await disk.save(state, expected: nil)
            let share = AgentShare()
            let rpc = Transport(share)
            func call(_ method: String, _ args: Payload) throws -> String {
                let bytes = try JSONSerialization.data(
                    withJSONObject: ["jsonrpc": "2.0", "id": 7, "method": method, "params": args] as Payload)
                return String(decoding: try XCTUnwrap(rpc.respond(bytes)), as: UTF8.self)
            }
            _ = try call("initialize", ["protocolVersion": "2025-11-25"])
            let p = try await disk.projection()
            XCTAssertTrue(p.ready)
            XCTAssertEqual(p.accountCount, 1)
            XCTAssertNil(share.grant)
            let tool = ["name": "spending_clusters"]
            XCTAssertTrue(try call("tools/call", tool).contains("Access closed"))
            for bad in [0, 1, 16, 100] {
                XCTAssertThrowsError(try p.allow(share, tools: ["spending_clusters"], minutes: bad))
            }
            XCTAssertThrowsError(try p.allow(share, tools: ["unlisted"], minutes: 5))
            XCTAssertThrowsError(try p.allow(share, tools: [], minutes: 5))
            try p.allow(share, tools: ["spending_clusters"], minutes: 5)
            let list = try call("tools/list", [:])
            XCTAssertTrue(list.contains("spending_clusters"))
            XCTAssertFalse(list.contains("recurring_costs"))
            let answer = try call("tools/call", tool)
            XCTAssertTrue(answer.contains("2300"))
            for value in ["Synthetic", doc.note, account.uuidString, old.uuidString] {
                XCTAssertFalse(answer.contains(value))
            }
            XCTAssertTrue(try call("tools/call", ["name": "recurring_costs"]).contains("outside"))
            XCTAssertEqual(share.recentReads.count, 2)
            let next = try await otherWindow.save(state, expected: old)
            XCTAssertTrue(try call("tools/call", tool).contains("Access closed"))
            XCTAssertFalse(p.ready)
            XCTAssertThrowsError(try p.allow(share, tools: ["spending_clusters"], minutes: 5))
            XCTAssertTrue(share.recentReads.isEmpty)
            let fresh = try await disk.projection()
            try fresh.allow(share, tools: Coach.toolNames, minutes: 15)
            try await otherWindow.remove(expected: next)
            XCTAssertNil(share.grant)
            XCTAssertFalse(fresh.ready)
        }
    }
#endif
